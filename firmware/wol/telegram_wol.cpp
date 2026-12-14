#include "telegram_wol.h"
#if !defined(LITE_VERSION)

#include "core/config.h"
#include "core/display.h"
#include "core/mykeyboard.h"
#include "core/utils.h"
#include "core/wifi/wifi_common.h"
#include "wol.h"
#include "wol_hosts.h"
#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <esp_heap_caps.h>
#include <cctype> // isalnum for urlEncode
#include <freertos/semphr.h> // config lock shared with the WebUI save path
#include <freertos/idf_additions.h> // prefer PSRAM for TLS-heavy task stacks
#include <globals.h>

namespace wolbot {

namespace {

constexpr const char *kHost = "api.telegram.org";

/**
 * Root CA for api.telegram.org: Go Daddy Root Certificate Authority - G2.
 *
 * Verified against the system trust store before use:
 *   subject/issuer : CN = Go Daddy Root Certificate Authority - G2
 *   valid          : 2009-09-01 .. 2037-12-31
 *   SHA-256        : 45:14:0B:32:47:EB:9C:C8:C5:B4:F0:D7:B5:30:91:F7:
 *                    32:92:08:9E:6E:5A:63:E2:74:9D:D3:AC:A9:19:8E:DA
 *
 * api.telegram.org currently serves a leaf under GoDaddy TLS Intermediate CA DV
 * R1v1 -> GoDaddy TLS Root CA R1 -> this G2 root. The old
 * TELEGRAM_CERTIFICATE_ROOT constant used by many sketches is GoDaddy *Class 2*,
 * which expired in 2021 and fails the handshake now, so it is deliberately not
 * used here.
 */
const char kTelegramRootCa[] = R"CERT(
-----BEGIN CERTIFICATE-----
MIIDxTCCAq2gAwIBAgIBADANBgkqhkiG9w0BAQsFADCBgzELMAkGA1UEBhMCVVMx
EDAOBgNVBAgTB0FyaXpvbmExEzARBgNVBAcTClNjb3R0c2RhbGUxGjAYBgNVBAoT
EUdvRGFkZHkuY29tLCBJbmMuMTEwLwYDVQQDEyhHbyBEYWRkeSBSb290IENlcnRp
ZmljYXRlIEF1dGhvcml0eSAtIEcyMB4XDTA5MDkwMTAwMDAwMFoXDTM3MTIzMTIz
NTk1OVowgYMxCzAJBgNVBAYTAlVTMRAwDgYDVQQIEwdBcml6b25hMRMwEQYDVQQH
EwpTY290dHNkYWxlMRowGAYDVQQKExFHb0RhZGR5LmNvbSwgSW5jLjExMC8GA1UE
AxMoR28gRGFkZHkgUm9vdCBDZXJ0aWZpY2F0ZSBBdXRob3JpdHkgLSBHMjCCASIw
DQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAL9xYgjx+lk09xvJGKP3gElY6SKD
E6bFIEMBO4Tx5oVJnyfq9oQbTqC023CYxzIBsQU+B07u9PpPL1kwIuerGVZr4oAH
/PMWdYA5UXvl+TW2dE6pjYIT5LY/qQOD+qK+ihVqf94Lw7YZFAXK6sOoBJQ7Rnwy
DfMAZiLIjWltNowRGLfTshxgtDj6AozO091GB94KPutdfMh8+7ArU6SSYmlRJQVh
GkSBjCypQ5Yj36w6gZoOKcUcqeldHraenjAKOc7xiID7S13MMuyFYkMlNAJWJwGR
tDtwKj9useiciAF9n9T521NtYJ2/LOdYq7hfRvzOxBsDPAnrSTFcaUaz4EcCAwEA
AaNCMEAwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMCAQYwHQYDVR0OBBYE
FDqahQcQZyi27/a9BUFuIMGU2g/eMA0GCSqGSIb3DQEBCwUAA4IBAQCZ21151fmX
WWcDYfF+OwYxdS2hII5PZYe096acvNjpL9DbWu7PdIxztDhC2gV7+AJ1uP2lsdeu
9tfeE8tTEH6KRtGX+rcuKxGrkLAngPnon1rpN5+r5N9ss4UXnT3ZJE95kTXWXwTr
gIOrmgIttRD02JDHBHNA7XIloKmf7J6raBKZV8aPEjoJpL1E/QYVN8Gb5DKj7Tjo
2GTzLH4U/ALqn83/B2gX2yKQOC16jdFU8WnjXzPKej17CuPKf1855eJ1usV2GDPO
LPAvTK33sefOT6jEm0pUBsV/fdUID+Ic/n4XuKxe9tQWskMJDE32p2u0mYRlynqI
4uJEvlz36hz1
-----END CERTIFICATE-----
)CERT";

/** What the bot answers to. Kept short so replies fit the 284 px panel. */
constexpr const char *kHelpText =
    "Commands:\n"
    "/wake <name>  wake a machine\n"
    "/hosts        list your machines\n"
    "/status       board health\n"
    "/help         this list\n"
    "\n"
    "Names are set in the WebUI, so you never type a MAC.";

struct BotState {
    TaskHandle_t task = nullptr;
    volatile bool stopRequested = false;
    volatile bool running = false;
    volatile uint32_t lastError = 0;
    volatile int64_t lastMessageId = 0;
    char statusText[64] = "idle";
    /**
     * Bumped by stop(). stop() waits for the worker to acknowledge and not for
     * it to finish: a worker parked in a 20 s long-poll would otherwise block
     * the caller (the HTTP task, when the WebUI stops the bot) for that long.
     */
    volatile uint32_t stopEpoch = 0;

    /** Set by applyConfig(); the worker re-reads the token on its next loop. */
    volatile bool configDirty = false;

    /** Set by the worker right before it exits, so stop() can return early. */
    volatile bool stopAcked = false;

    /**
     * Parsed machine list. Static rather than a local: it is 312 bytes, and the
     * worker's task stack also has to hold a TLS handshake (~8 KB). Only the bot
     * task touches this, so no lock is needed.
     */
    wolhosts::Host hosts[wolhosts::kMaxHosts];
};

/**
 * Reading a mutable String (bruceConfig.wolBotToken) while another task rewrites
 * it can hand back a torn pointer. The token is only copied under this lock, and
 * so is the config write, so a WebUI save cannot corrupt a live read.
 */
SemaphoreHandle_t s_configLock = nullptr;

BotState s_state;

} // namespace

// ---------------------------------------------------------------------------
// Pure helpers (host-tested; no radio, no display)
// ---------------------------------------------------------------------------

/** Extract the "/command" token from a Telegram message, lowercased. */
void parseCommand(const char *text, char *out, size_t outSize) {
    if (outSize == 0) return;
    out[0] = '\0';
    if (text == nullptr) return;

    while (*text == ' ') text++;
    if (*text != '/') return;
    text++;

    size_t i = 0;
    while (*text && *text != ' ' && *text != '@' && i + 1 < outSize) {
        char c = *text++;
        if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
        out[i++] = c;
    }
    out[i] = '\0';
}

/**
 * Pull the first MAC-looking argument out of a command line.
 * Accepts "/wake AA:BB:CC:DD:EE:FF" and "/wake@MyBot aabbccddeeff".
 */
bool extractMacArgument(const char *text, char *out, size_t outSize) {
    if (text == nullptr || outSize == 0) return false;
    const char *p = text;
    bool skippedCommand = false;

    while (*p) {
        while (*p == ' ') p++;
        if (!*p) break;
        const char *start = p;
        while (*p && *p != ' ') p++;
        size_t len = (size_t)(p - start);
        if (!skippedCommand && *start == '/') {
            skippedCommand = true;
            continue;
        }
        if (len < outSize) {
            memcpy(out, start, len);
            out[len] = '\0';
            return true;
        }
    }
    return false;
}

/** True when this chat is the one the owner configured. */
bool isAllowedChat(const char *configuredChatId, int64_t incomingChatId) {
    if (configuredChatId == nullptr || configuredChatId[0] == '\0') return false;
    char buf[24];
    snprintf(buf, sizeof(buf), "%lld", (long long)incomingChatId);
    return strcmp(buf, configuredChatId) == 0;
}

// ---------------------------------------------------------------------------
// Telegram I/O
// ---------------------------------------------------------------------------

namespace {

/**
 * Recover JSON from a raw HTTP response if a proxy unexpectedly returns framing.
 * Normal Telegram replies are already de-framed by HTTPClient::getString().
 */
String httpBody(const String &raw) {
    int headEnd = raw.indexOf("\r\n\r\n");
    int bodyStart = headEnd >= 0 ? headEnd + 4 : 0;
    if (headEnd < 0) {
        int lf = raw.indexOf("\n\n");
        int brace = raw.indexOf("{");
        if (brace >= 0) bodyStart = brace;
        else if (lf >= 0) bodyStart = lf + 2;
        else return String();
    }

    String body = raw.substring(bodyStart);
    String headers = raw.substring(0, headEnd >= 0 ? headEnd : bodyStart);
    if (headers.indexOf("chunked") < 0) return body;

    String decoded;
    decoded.reserve(body.length());
    int pos = 0;
    while (pos < (int)body.length()) {
        int lineEnd = body.indexOf("\r\n", pos);
        int lineBytes = 2;
        if (lineEnd < 0) {
            lineEnd = body.indexOf("\n", pos);
            lineBytes = 1;
        }
        if (lineEnd < 0) break;
        String sizeText = body.substring(pos, lineEnd);
        char *end = nullptr;
        long size = strtol(sizeText.c_str(), &end, 16);
        if (end == sizeText.c_str() || size <= 0) break;
        int start = lineEnd + lineBytes;
        if (start >= (int)body.length()) break;
        if (start + size > (int)body.length()) size = body.length() - start;
        decoded += body.substring(start, start + size);
        pos = start + size + lineBytes;
    }
    // A proxy with a wrong chunk length can leave the terminal marker appended
    // to the JSON. Trim it rather than turning an otherwise useful reply invalid.
    int tail = decoded.lastIndexOf("\r\n0\r\n");
    if (tail < 0) tail = decoded.lastIndexOf("\r\n0");
    if (tail >= 0) decoded = decoded.substring(0, tail);
    return decoded;
}

// Always POST: the Bot API accepts every method as POST with a form body.
// HTTPClient owns status parsing, chunk decoding, and the close/FIN read race.
bool httpsRequest(const String &pathAndQuery, const String &body, String &responseOut) {
    responseOut = "";
    WiFiClientSecure client;
    client.setCACert(kTelegramRootCa);
    client.setTimeout(kReadTimeoutSeconds);

    HTTPClient http;
    http.setBufferSize(2048); // keep Telegram's HTTP working buffer modest
    http.setReuse(false);
    http.setConnectTimeout(15000);
    if (!http.begin(client, String("https://") + kHost + pathAndQuery)) {
        snprintf(s_state.statusText, sizeof(s_state.statusText), "http begin failed");
        return false;
    }
    http.addHeader("Content-Type", "application/x-www-form-urlencoded");
    const int status = http.POST((uint8_t *)body.c_str(), body.length());
    if (status < 0) {
        snprintf(s_state.statusText, sizeof(s_state.statusText), "http transport error");
        http.end();
        return false;
    }

    // HTTPClient returns the response body only (no status/header/chunk framing).
    // A 304 is an empty long-poll result, not malformed JSON. Normalize it to
    // Telegram's usual empty-result shape so the worker can keep polling.
    responseOut = http.getString();
    http.end();
    if (status == 304 && responseOut.length() == 0) {
        responseOut = "{\"ok\":true,\"result\":[]}";
        return true;
    }

    // Keep defensive support for intermediaries that embed a complete HTTP reply.
    if (responseOut.length() > 0 && responseOut[0] != '{' && responseOut[0] != '[') {
        String recovered = httpBody(responseOut);
        if (recovered.length() > 0) responseOut = recovered;
    }
    if (responseOut.length() == 0) {
        snprintf(s_state.statusText, sizeof(s_state.statusText), "empty HTTP %d reply", status);
        return false;
    }
    return true;
}

/** 64-bit integer as text. Arduino's String has no confirmed long long ctor. */
String int64ToString(int64_t value) {
    char buf[24];
    snprintf(buf, sizeof(buf), "%lld", (long long)value);
    return String(buf);
}

String urlEncode(const String &in) {
    String out;
    for (size_t i = 0; i < in.length(); i++) {
        char c = in[i];
        if (isalnum((unsigned char)c) || c == '-' || c == '_' || c == '.' || c == '~') {
            out += c;
        } else {
            char buf[4];
            snprintf(buf, sizeof(buf), "%%%02X", (unsigned char)c);
            out += buf;
        }
    }
    return out;
}

void sendMessage(const String &token, int64_t chatId, const String &text) {
    String body = "chat_id=" + int64ToString(chatId) + "&text=" + urlEncode(text);
    String resp;
    httpsRequest("/bot" + token + "/sendMessage", body, resp);
}

/**
 * Pull the single argument after the command, if any.
 * "/wake desktop" -> "desktop"; "/wake" -> ""; "/wake@Bot x" -> "x".
 */
void commandArgument(const char *text, char *out, size_t outSize) {
    if (out == nullptr || outSize == 0) return;
    out[0] = '\0';
    if (text == nullptr) return;
    const char *p = text;
    bool skippedCommand = false;
    while (*p) {
        while (*p == ' ') p++;
        if (!*p) break;
        const char *start = p;
        while (*p && *p != ' ') p++;
        if (!skippedCommand) {
            skippedCommand = true;
            continue;
        }
        size_t len = (size_t)(p - start);
        if (len >= outSize) len = outSize - 1;
        memcpy(out, start, len);
        out[len] = '\0';
        return;
    }
}

/** Parse the saved list into the worker's static buffer. */
uint8_t loadHosts() {
    return wolhosts::parseHosts(bruceConfig.wolHosts.c_str(), s_state.hosts, wolhosts::kMaxHosts);
}

void wakeByMac(const String &token, int64_t chatId, const char *macText, const char *label) {
    uint8_t mac[6];
    if (!wol::parseMac(macText, mac)) {
        sendMessage(token, chatId, String("Saved MAC looks broken: ") + macText);
        return;
    }
    if (WiFi.status() != WL_CONNECTED) {
        sendMessage(token, chatId, "Board is not on Wi-Fi");
        return;
    }
    if (wol::sendMagicPacket(mac)) {
        s_state.lastError = 0;
        sendMessage(token, chatId, String("Magic packet sent to ") + label);
    } else {
        s_state.lastError = millis();
        sendMessage(token, chatId, "Send failed (no broadcast address?)");
    }
}

void handleCommand(const String &token, int64_t chatId, const String &text) {
    char cmd[24];
    parseCommand(text.c_str(), cmd, sizeof(cmd));

    if (strcmp(cmd, "wake") == 0) {
        char arg[wolhosts::kMaxNameLen + 1];
        commandArgument(text.c_str(), arg, sizeof(arg));

        // A MAC is still accepted so an old habit keeps working, but it is no
        // longer required and the help text no longer advertises it.
        if (arg[0] != '\0' && strchr(arg, ':') != nullptr) {
            uint8_t probe[6];
            if (wol::parseMac(arg, probe)) {
                wakeByMac(token, chatId, arg, arg);
                return;
            }
        }

        char name[wolhosts::kMaxNameLen + 1];
        wolhosts::normalizeName(arg, name, sizeof(name));
        uint8_t count = loadHosts();
        wolhosts::Host *hosts = s_state.hosts;

        // A bare "/wake" means "the machine I use": the marked default, or the
        // only one saved. With several saved and no default, refuse and list
        // them rather than pick one at random.
        if (name[0] == '\0') {
            const char *def = bruceConfig.wolDefaultHost.c_str();
            if (def[0] != '\0') {
                snprintf(name, sizeof(name), "%s", def);
            } else if (count == 1) {
                // Exactly one machine saved: a bare "/wake" needs no name and no
                // default. Without this the lookup below received an empty name
                // and reported "no machine named ".
                snprintf(name, sizeof(name), "%s", hosts[0].name);
            } else {
                sendMessage(token, chatId, wolhosts::formatHostList(hosts, count, ""));
                return;
            }
        }

        char macText[18];
        if (!wolhosts::findHost(hosts, count, name, macText, sizeof(macText), true)) {
            String reply = String("No machine named ") + name + ".\n";
            reply += wolhosts::formatHostList(hosts, count, bruceConfig.wolDefaultHost.c_str());
            sendMessage(token, chatId, reply);
            return;
        }
        wakeByMac(token, chatId, macText, name);
        return;
    }

    if (strcmp(cmd, "hosts") == 0) {
        uint8_t count = loadHosts();
        wolhosts::Host *hosts = s_state.hosts;
        sendMessage(token, chatId, wolhosts::formatHostList(hosts, count, bruceConfig.wolDefaultHost.c_str()));
        return;
    }

    if (strcmp(cmd, "status") == 0) {
        // int8_t/uint8_t must be widened: String(int8_t) is the *character*
        // constructor, so a direct insert produced an empty RSSI line.
        String msg = "Board: " + WiFi.localIP().toString() + "\n";
        msg += "RSSI: " + String((int)WiFi.RSSI()) + " dBm\n";
        msg += "Free heap: " + String((int)(ESP.getFreeHeap() / 1024)) + " KB\n";
        msg += "Uptime: " + String((long)(millis() / 60000)) + " min\n";
        uint8_t count = loadHosts();
        msg += "Machines saved: " + String((int)count);
        sendMessage(token, chatId, msg);
        return;
    }

    if (strcmp(cmd, "help") == 0 || strcmp(cmd, "start") == 0) {
        sendMessage(token, chatId, kHelpText);
        return;
    }

    if (cmd[0] != '\0') sendMessage(token, chatId, String("Unknown command: /") + cmd);
}

// ---------------------------------------------------------------------------
// Worker
// ---------------------------------------------------------------------------

/** Copy the token under the config lock so a concurrent save cannot tear it. */
String readBotToken() {
    if (s_configLock == nullptr) s_configLock = xSemaphoreCreateMutex();
    String copy;
    if (s_configLock != nullptr && xSemaphoreTake(s_configLock, pdMS_TO_TICKS(200)) == pdTRUE) {
        copy = bruceConfig.wolBotToken;
        xSemaphoreGive(s_configLock);
    } else {
        copy = bruceConfig.wolBotToken;
    }
    return copy;
}

String readBotChatId() {
    if (s_configLock == nullptr) s_configLock = xSemaphoreCreateMutex();
    String copy;
    if (s_configLock != nullptr && xSemaphoreTake(s_configLock, pdMS_TO_TICKS(200)) == pdTRUE) {
        copy = bruceConfig.wolBotChatId;
        xSemaphoreGive(s_configLock);
    } else {
        copy = bruceConfig.wolBotChatId;
    }
    return copy;
}

void botTask(void *param) {
    s_state.running = true;
    s_state.stopRequested = false;
    s_state.stopAcked = false;
    s_state.configDirty = false;

    String token = readBotToken();
    String chatId = readBotChatId();
    int64_t offset = 0;

    // Telegram queues updates while the board is off. Discard them on start so a
    // wake command sent days ago does not fire the moment the board boots.
    {
        String resp;
        httpsRequest("/bot" + token + "/getUpdates", "offset=-1&timeout=0", resp);
        int idx = resp.indexOf("\"update_id\":");
        if (idx >= 0) offset = resp.substring(idx + 12).toInt() + 1;
    }

    snprintf(s_state.statusText, sizeof(s_state.statusText), "polling");

    while (!s_state.stopRequested) {
        // The token and chat id can be changed from the WebUI while the bot runs.
        // Pick the new values up here instead of asking the user to stop and
        // start again: a wrong token saved once used to need a full round trip.
        if (s_state.configDirty) {
            String freshToken = readBotToken();
            String freshChat = readBotChatId();
            if (freshToken != token) {
                token = freshToken;
                offset = 0; // a different bot has its own update stream
                // Drain whatever the previous bot queued so an old /wake does
                // not fire at the first poll of the new token.
                String resp;
                if (token.length() > 0) {
                    httpsRequest("/bot" + token + "/getUpdates", "offset=-1&timeout=0", resp);
                    int idx = resp.indexOf("\"update_id\":");
                    if (idx >= 0) offset = resp.substring(idx + 12).toInt() + 1;
                }
            }
            chatId = freshChat;
            s_state.configDirty = false;
            snprintf(s_state.statusText, sizeof(s_state.statusText), "config applied");
        }

        if (WiFi.status() != WL_CONNECTED) {
            snprintf(s_state.statusText, sizeof(s_state.statusText), "waiting wifi");
            vTaskDelay(pdMS_TO_TICKS(5000));
            continue;
        }

        String body = "offset=" + int64ToString(offset) + "&timeout=" + String(kPollSeconds);
        String resp;
        if (!httpsRequest("/bot" + token + "/getUpdates", body, resp)) {
            s_state.lastError = millis();
            snprintf(s_state.statusText, sizeof(s_state.statusText), "poll error");
            vTaskDelay(pdMS_TO_TICKS(5000));
            continue;
        }

        JsonDocument doc;
        if (deserializeJson(doc, resp) != DeserializationError::Ok) {
            s_state.lastError = millis();
            snprintf(s_state.statusText, sizeof(s_state.statusText), "bad json");
            vTaskDelay(pdMS_TO_TICKS(2000));
            continue;
        }

        JsonArray results = doc["result"].as<JsonArray>();
        for (JsonObject update : results) {
            if (update["update_id"].is<int64_t>()) { offset = update["update_id"].as<int64_t>() + 1; }

            JsonObject message = update["message"];
            if (message.isNull()) continue;

            int64_t incomingChat = message["chat"]["id"] | 0;
            const char *text = message["text"] | "";

            // Only the owner may command the board. Showing the numeric id to an
            // unknown sender is deliberate: that is how the owner finds their id
            // the first time, and the id alone cannot be used to command it.
            if (!isAllowedChat(chatId.c_str(), incomingChat)) {
                if (text[0] != '\0') {
                    sendMessage(
                        token, incomingChat, String("Not authorized. Your chat id: ") + int64ToString(incomingChat)
                    );
                }
                continue;
            }

            if (text[0] != '\0') handleCommand(token, incomingChat, String(text));
        }

        snprintf(s_state.statusText, sizeof(s_state.statusText), "ok");
        vTaskDelay(pdMS_TO_TICKS(100));
    }

    s_state.stopAcked = true;
    s_state.running = false;
    s_state.task = nullptr;
    vTaskDelete(nullptr);
}

} // namespace

bool isRunning() { return s_state.running; }

const char *statusText() { return s_state.statusText; }

uint32_t stopEpoch() { return s_state.stopEpoch; }

void applyConfig() {
    // Touching a flag is all this does: saving the token from the WebUI must not
    // block the HTTP handler, and the worker re-reads on its own schedule.
    s_state.configDirty = true;
}

void requestStop() {
    // Flag only: safe to call from the HTTP task, which must not block for even
    // a second or every other page request queues behind it.
    if (!s_state.running) return;
    s_state.stopRequested = true;
    s_state.stopEpoch++;
}

void stop() {
    if (!s_state.running) return;
    s_state.stopRequested = true;
    s_state.stopEpoch++;
    // Do not vTaskDelete from outside: the worker frees its own stack after the
    // in-flight HTTPS request returns. Wait only for it to ACK the request, not
    // for it to exit, because a worker parked in a 20 s long-poll would block the
    // caller (the HTTP task, when the WebUI stops the bot) for that whole window.
    // Callers must invoke this from a task with a sensible stack, never from a
    // display callback.
    for (int i = 0; i < 50 && s_state.running && !s_state.stopAcked; i++) vTaskDelay(pdMS_TO_TICKS(20));
}

bool stopAcked() { return s_state.stopAcked; }

bool start() {
    if (isRunning()) return true;
    if (readBotToken().length() == 0 || readBotChatId().length() == 0) return false;
    if (ESP.getFreeHeap() < kMinFreeHeap) return false;
    // The radio is the caller's job for the menu path; the WebUI already runs on
    // STA when it serves a page, so requiring WIFI_STA here would open a menu on
    // top of the browser.
    const UBaseType_t stackCaps = heap_caps_get_total_size(MALLOC_CAP_SPIRAM) > 0
                                     ? MALLOC_CAP_SPIRAM
                                     : MALLOC_CAP_INTERNAL;
    return xTaskCreatePinnedToCoreWithCaps(
               botTask, "tgWol", kTaskStack, nullptr, kTaskPriority, nullptr, 1, stackCaps
           ) == pdPASS;
}

void telegramMenu() {
    bool rebuild = true;
    while (rebuild) {
        rebuild = false;
        String tokenLabel = bruceConfig.wolBotToken.length() == 0
                                ? String("Bot token: not set")
                                : String("Bot token: ") + String(bruceConfig.wolBotToken.length()) + " chars";
        String chatLabel = bruceConfig.wolBotChatId.length() == 0
                               ? String("Chat id: not set")
                               : String("Chat id: ") + bruceConfig.wolBotChatId;
        // A bare "/wake" needs a default. Show it here, because this menu is the
        // only place on the device that mentions it - the WebUI sets it.
        uint8_t savedCount = loadHosts();
        String machineLabel;
        if (savedCount == 0) {
            machineLabel = "Machines: none (set in WebUI)";
        } else {
            machineLabel = String("Machines: ") + String((int)savedCount);
            machineLabel += bruceConfig.wolDefaultHost.length() ? " (default " + bruceConfig.wolDefaultHost + ")" : "";
        }

        options = {
            {isRunning() ? "Stop bot" : "Start bot",
             [&rebuild]() {
                 if (isRunning()) {
                     stop();
                     rebuild = true;
                     return;
                 }
                 if (bruceConfig.wolBotToken.length() == 0 || bruceConfig.wolBotChatId.length() == 0) {
                     displayError("Set token and chat id", true);
                     return;
                 }
                 if (ESP.getFreeHeap() < kMinFreeHeap) {
                     displayError("Not enough RAM", true);
                     return;
                 }
                 if (!wifiConnectMenu(WIFI_STA)) return;

                 if (!start()) {
                     displayError("Task create failed", true);
                     return;
                 }
                 rebuild = true;
             }},
            {tokenLabel, [&rebuild]() {
                 String typed = keyboard("", 64, "Bot token");
                 if (typed.length() == 0 || typed == "\x1B") return;
                 bruceConfig.setWolBotToken(typed);
                 rebuild = true;
             }},
            {chatLabel, [&rebuild]() {
                 String typed = num_keyboard("", 20, "Your chat id");
                 if (typed.length() == 0 || typed == "\x1B") return;
                 bruceConfig.setWolBotChatId(typed);
                 rebuild = true;
             }},
            {machineLabel, []() {
                 // Read-only, and deliberately short: the panel is 284 px wide and
                 // the reason this text exists at all is to say where to edit.
                 // Typing a 46-char token or a name with three buttons is exactly
                 // what the WebUI panel is for.
                 loadHosts();
                 String msg = "Set in WebUI:\nDashboard > Wake on LAN";
                 for (uint8_t i = 0; i < wolhosts::kMaxHosts && s_state.hosts[i].name[0]; i++) {
                     msg += "\n";
                     msg += s_state.hosts[i].name;
                 }
                 displayInfo(msg, true);
             }},
            {"Back", [&rebuild]() {
                 rebuild = false;
                 returnToMenu = true;
             }},
        };
        addOptionToMainMenu();
        loopOptions(options, MENU_TYPE_SUBMENU, "Telegram WoL");
        if (returnToMenu) rebuild = false;
    }
}

} // namespace wolbot

#endif // LITE_VERSION
