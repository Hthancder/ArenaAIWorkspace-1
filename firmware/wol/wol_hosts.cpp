#include "wol_hosts.h"
#if !defined(LITE_VERSION)

#include <ArduinoJson.h>
#include <cstring>

namespace wolhosts {

namespace {

bool isAllowedNameChar(char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_';
}

/** "AABBCCDDEEFF" or "AA:BB:...": six hex octets with optional separators. */
bool looksLikeMac(const char *name, size_t length) {
    size_t digits = 0;
    for (size_t i = 0; i < length; i++) {
        char c = name[i];
        if (c == ':' || c == '-' || c == '.') continue;
        bool hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
        if (!hex) return false;
        digits++;
    }
    return digits == 12;
}

} // namespace

bool isValidName(const char *name, size_t length, bool requireLower) {
    if (name == nullptr || length == 0 || length > kMaxNameLen) return false;
    for (size_t i = 0; i < length; i++) {
        char c = name[i];
        if (!isAllowedNameChar(c)) return false;
        if (requireLower && c >= 'A' && c <= 'Z') return false;
    }
    // A name that parses as a MAC would make "/wake <arg>" ambiguous for the
    // reader and is certainly a mistake: the owner meant to paste a MAC.
    if (looksLikeMac(name, length)) return false;
    return true;
}

void normalizeName(const char *in, char *out, size_t outSize) {
    if (out == nullptr || outSize == 0) return;
    out[0] = '\0';
    if (in == nullptr) return;
    size_t i = 0;
    while (*in && i + 1 < outSize) {
        char c = *in++;
        if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
        out[i++] = c;
    }
    out[i] = '\0';
}

uint8_t parseHosts(const char *json, Host *out, uint8_t maxHosts) {
    if (out == nullptr || maxHosts == 0) return 0;
    if (json == nullptr || json[0] == '\0') return 0;

    JsonDocument doc;
    if (deserializeJson(doc, json) != DeserializationError::Ok) return 0;

    JsonArray entries = doc.as<JsonArray>();
    uint8_t count = 0;
    for (JsonObject entry : entries) {
        if (count >= maxHosts) break;
        const char *rawName = entry["name"] | "";
        const char *mac = entry["mac"] | "";
        char name[kMaxNameLen + 1];
        normalizeName(rawName, name, sizeof(name));
        if (!isValidName(name, strlen(name))) continue;
        if (strlen(mac) != 17) continue; // canonical form only
        bool duplicate = false;
        for (uint8_t i = 0; i < count; i++) {
            if (strcmp(out[i].name, name) == 0) { duplicate = true; break; }
        }
        if (duplicate) continue;
        snprintf(out[count].name, sizeof(out[count].name), "%s", name);
        snprintf(out[count].mac, sizeof(out[count].mac), "%s", mac);
        count++;
    }
    return count;
}

String hostsToJson(const Host *hosts, uint8_t count) {
    if (hosts == nullptr || count == 0) return String("[]");
    JsonDocument doc;
    JsonArray array = doc.to<JsonArray>();
    for (uint8_t i = 0; i < count; i++) {
        JsonObject entry = array.add<JsonObject>();
        entry["name"] = hosts[i].name;
        entry["mac"] = hosts[i].mac;
    }
    String out;
    serializeJson(doc, out);
    return out;
}

String setHost(const String &json, const char *name, const char *mac, bool &replaced) {
    replaced = false;
    if (name == nullptr || mac == nullptr) return json;

    Host hosts[kMaxHosts];
    uint8_t count = parseHosts(json.c_str(), hosts, kMaxHosts);

    bool found = false;
    for (uint8_t i = 0; i < count; i++) {
        if (strcmp(hosts[i].name, name) == 0) {
            snprintf(hosts[i].mac, sizeof(hosts[i].mac), "%s", mac);
            found = true;
            replaced = true;
            break;
        }
    }
    if (!found) {
        if (count >= kMaxHosts) return json; // full: caller reports it, nothing changes
        snprintf(hosts[count].name, sizeof(hosts[count].name), "%s", name);
        snprintf(hosts[count].mac, sizeof(hosts[count].mac), "%s", mac);
        count++;
    }

    // Keep the list ordered: the Telegram reply is then stable between calls.
    for (uint8_t i = 1; i < count; i++) {
        Host key = hosts[i];
        int j = (int)i - 1;
        while (j >= 0 && strcmp(hosts[j].name, key.name) > 0) {
            hosts[j + 1] = hosts[j];
            j--;
        }
        hosts[j + 1] = key;
    }
    return hostsToJson(hosts, count);
}

String removeHost(const String &json, const char *name) {
    if (name == nullptr) return json;
    Host hosts[kMaxHosts];
    uint8_t count = parseHosts(json.c_str(), hosts, kMaxHosts);
    Host kept[kMaxHosts];
    uint8_t keptCount = 0;
    for (uint8_t i = 0; i < count; i++) {
        if (strcmp(hosts[i].name, name) == 0) continue;
        kept[keptCount++] = hosts[i];
    }
    if (keptCount == count) return json; // nothing matched: do not rewrite flash
    return hostsToJson(kept, keptCount);
}

bool findHost(
    const Host *hosts, uint8_t count, const char *name, char *macOut, size_t macSize, bool uniqueWhenOne
) {
    if (hosts == nullptr || macOut == nullptr || macSize == 0) return false;
    macOut[0] = '\0';

    if (name == nullptr || name[0] == '\0') {
        if (!uniqueWhenOne || count != 1) return false;
        snprintf(macOut, macSize, "%s", hosts[0].mac);
        return true;
    }

    for (uint8_t i = 0; i < count; i++) {
        if (strcmp(hosts[i].name, name) == 0) {
            snprintf(macOut, macSize, "%s", hosts[i].mac);
            return true;
        }
    }
    return false;
}

String formatHostList(const Host *hosts, uint8_t count, const char *markDefault) {
    if (hosts == nullptr || count == 0) {
        return String("No machines saved yet. Add one in the WebUI (Wake on LAN panel).");
    }
    String out = "Machines:\n";
    for (uint8_t i = 0; i < count; i++) {
        bool isDefault = markDefault != nullptr && markDefault[0] != '\0' && strcmp(hosts[i].name, markDefault) == 0;
        out += isDefault ? "> " : "  ";
        out += hosts[i].name;
        out += "  ";
        out += hosts[i].mac;
        out += "\n";
    }
    if (count == 1) {
        out += "Send /wake to wake it.";
    } else if (markDefault != nullptr && markDefault[0] != '\0') {
        out += "A bare /wake wakes the machine marked >.";
    } else {
        out += "Send /wake <name>. Mark a default in the WebUI to use a bare /wake.";
    }
    return out;
}

} // namespace wolhosts

#endif // LITE_VERSION
