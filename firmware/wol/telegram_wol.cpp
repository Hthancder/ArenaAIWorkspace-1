#include "telegram_wol.h"
#if !defined(LITE_VERSION)

#include "core/config.h"
#include "core/display.h"
#include "core/mykeyboard.h"
#include "core/utils.h"
#include "core/wifi/wifi_common.h"
#include "wol.h"
#include <ArduinoJson.h>
#include <WiFiClientSecure.h>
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
    "/wake <mac>  send magic packet\n"
    "/hosts       list known MACs\n"
    "/status      board health\n"
    "/help        this list";

struct BotState {
    TaskHandle_t task = nullptr;
    volatile bool stopRequested = false;
    volatile bool running = false;
    volatile uint32_t lastError = 0;
    volatile int64_t lastMessageId = 0;
    char statusText[64] = "idle";
};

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

// Always POST: the Bot API accepts every method as POST with a form body.
bool httpsRequest(const String &pathAndQuery, const String &body, String &responseOut) {
    WiFiClientSecure client;
    client.setCACert(kTelegramRootCa);
    client.setTimeout(15);

    if (!client.connect(kHost, 443)) {
        snprintf(s_state.statusText, sizeof(s_state.statusText), "connect failed");
        return false;
    }

    client.print(String("POST ") + pathAndQuery + " HTTP/1.1\r\n");
    client.print(String("Host: ") + kHost + "\r\n");
    client.print("Connection: close\r\n");
    client.print("Content-Type: application/x-www-form-urlencoded\r\n");
    client.print(String("Content-Length: ") + body.length() + "\r\n\r\n");
    client.print(body);

    // Read the whole response; Connection: close means the socket ends it.
    responseOut = "";
    uint32_t deadline = millis() + 30000;
    while (client.connected() && millis() < deadline) {
        while (client.available()) {
            char c = (char)client.read();
            responseOut += c;
            // Guard the heap: a runaway response must not exhaust the board.
            if (responseOut.length() > 20000) break;
        }
        if (!client.connected()) break;
        vTaskDelay(pdMS_TO_TICKS(5));
    }
    client.stop();
    return responseOut.length() > 0;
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

void handleCommand(const String &token, int64_t chatId, const String &text) {
    char cmd[24];
    parseCommand(text.c_str(), cmd, sizeof(cmd));

    if (strcmp(cmd, "wake") == 0) {
        char macText[20];
        if (!extractMacArgument(text.c_str(), macText, sizeof(macText))) {
            sendMessage(token, chatId, "Usage: /wake AA:BB:CC:DD:EE:FF");
            return;
        }
        uint8_t mac[6];
        if (!wol::parseMac(macText, mac)) {
            sendMessage(token, chatId, String("Bad MAC: ") + macText);
            return;
        }
        if (WiFi.status() != WL_CONNECTED) {
            sendMessage(token, chatId, "Board is not on Wi-Fi");
            return;
        }
        bool ok = wol::sendMagicPacket(mac);
        if (ok) {
            s_state.lastError = 0;
            sendMessage(token, chatId, String("Magic packet sent to ") + macText);
        } else {
            s_state.lastError = millis();
            sendMessage(token, chatId, "Send failed (no broadcast address?)");
        }
        return;
    }

    if (strcmp(cmd, "status") == 0) {
        String msg = "Board: " + WiFi.localIP().toString() + "\n";
        msg += "RSSI: " + String(WiFi.RSSI()) + " dBm\n";
        msg += "Free heap: " + String(ESP.getFreeHeap() / 1024) + " KB\n";
        msg += "Uptime: " + String(millis() / 60000) + " min";
        sendMessage(token, chatId, msg);
        return;
    }

    if (strcmp(cmd, "hosts") == 0) {
        sendMessage(token, chatId, "Use /wake <mac>. Known MACs are in the LAN scan menu.");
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

void botTask(void *param) {
    s_state.running = true;
    s_state.stopRequested = false;

    String token = bruceConfig.wolBotToken;
    String chatId = bruceConfig.wolBotChatId;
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

    s_state.running = false;
    s_state.task = nullptr;
    vTaskDelete(nullptr);
}

} // namespace

bool isRunning() { return s_state.running; }

void stop() {
    if (!s_state.running) return;
    s_state.stopRequested = true;
    // Do not vTaskDelete from outside: the worker frees its own stack after the
    // in-flight HTTPS request returns. Give it room for the poll timeout.
    for (int i = 0; i < 300 && s_state.running; i++) vTaskDelay(pdMS_TO_TICKS(100));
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

                 if (xTaskCreatePinnedToCore(
                         botTask, "tgWol", kTaskStack, nullptr, kTaskPriority, nullptr, 1
                     ) != pdPASS) {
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
