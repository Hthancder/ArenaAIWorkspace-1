#include "wol.h"
#if !defined(LITE_VERSION)

#include "core/display.h"
#include "core/mykeyboard.h"
#include "core/utils.h" // addOptionToMainMenu()
#include "core/wifi/wifi_common.h"
#include "lwip/etharp.h"
#include "lwip/netif.h"
#include <WiFiUdp.h>
#include <esp_netif.h>
#include <esp_netif_net_stack.h>
#include <globals.h>
#include <vector>

namespace wol {

bool parseMac(const char *text, uint8_t out[6]) {
    if (text == nullptr) return false;

    auto hexValue = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };

    uint8_t octets[6];
    int count = 0;
    const char *p = text;

    // Trim leading whitespace: text pasted from a terminal usually carries it.
    while (*p == ' ' || *p == '\t') p++;

    while (true) {
        // Skip separators and stray whitespace first: trailing spaces must not
        // look like a seventh octet.
        while (*p == ':' || *p == '-' || *p == ' ' || *p == '\t') p++;
        if (!*p) break;
        // More than six octets means the string is wrong. Reject it instead of
        // guessing which part to ignore, so a typo cannot wake a different host.
        if (count >= 6) return false;
        int high = hexValue(*p++);
        if (high < 0) return false;
        int low = hexValue(*p++);
        if (low < 0) return false;
        octets[count++] = static_cast<uint8_t>((high << 4) | low);
    }

    if (count != 6) return false;
    memcpy(out, octets, 6);
    return true;
}

void buildMagicPacket(const uint8_t mac[6], uint8_t out[kMagicPacketLen]) {
    memset(out, 0xFF, 6);
    for (size_t i = 0; i < 16; i++) { memcpy(&out[6 + i * 6], mac, 6); }
}

IPAddress currentBroadcast() {
    IPAddress ip = WiFi.localIP();
    IPAddress mask = WiFi.subnetMask();
    IPAddress broadcast;
    for (int i = 0; i < 4; i++) { broadcast[i] = static_cast<uint8_t>(ip[i] | ~mask[i]); }
    return broadcast;
}

bool sendMagicPacket(const uint8_t mac[6], uint8_t repeat, uint16_t port) {
    uint8_t packet[kMagicPacketLen];
    buildMagicPacket(mac, packet);

    // 255.255.255.255 is dropped by many routers, so aim at the broadcast address
    // of the subnet the radio is actually joined to.
    IPAddress broadcast = currentBroadcast();
    if (broadcast == IPAddress(0, 0, 0, 0)) return false;

    WiFiUDP udp;
    if (!udp.begin(0)) return false; // any local port; the NIC scans the payload

    bool sent = false;
    for (uint8_t i = 0; i < repeat; i++) {
        udp.beginPacket(broadcast, port);
        udp.write(packet, sizeof(packet));
        if (udp.endPacket() > 0) sent = true;
        if (i + 1 < repeat) vTaskDelay(pdMS_TO_TICKS(100));
    }
    udp.stop();
    return sent;
}

namespace {

struct WolHost {
    IPAddress ip;
    String mac;
};

String formatMac(const uint8_t mac[6]) {
    char buf[18];
    snprintf(buf, sizeof(buf), "%02X:%02X:%02X:%02X:%02X:%02X", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
    return String(buf);
}

bool ensureStaConnected() {
    // A magic packet is useless from AP mode: the radio has to be joined to the
    // same network as the target. wifiConnectMenu() returns false on Esc.
    if (WiFi.status() == WL_CONNECTED) return true;
    wifiConnectMenu(WIFI_STA);
    return WiFi.status() == WL_CONNECTED;
}

/**
 * Hosts the board has talked to recently.
 *
 * ARPScanner cannot be reused here: its only output is an interactive menu
 * (afterScanOptions) and its list is private. Reading the lwIP ARP table is the
 * same mechanism netcut.cpp uses for the Wi-Fi interface (etharp_get_entry), so
 * the entries are ones the stack already resolved.
 */
std::vector<WolHost> arpHosts() {
    std::vector<WolHost> found;
    esp_netif_t *sta = esp_netif_get_handle_from_ifkey("WIFI_STA_DEF");
    if (sta == nullptr) return found;
    struct netif *iface = static_cast<struct netif *>(esp_netif_get_netif_impl(sta));
    if (iface == nullptr) return found;

    for (uint32_t i = 0; i < ARP_TABLE_SIZE; i++) {
        ip4_addr_t *ipRet = nullptr;
        eth_addr *ethRet = nullptr;
        struct netif *entryIf = nullptr;
        if (!etharp_get_entry(i, &ipRet, &entryIf, &ethRet)) continue;
        if (ipRet == nullptr || ethRet == nullptr) continue;
        if (entryIf != iface) continue; // only hosts on the network we joined

        bool allZero = true, allFF = true;
        for (int b = 0; b < 6; b++) {
            if (ethRet->addr[b] != 0x00) allZero = false;
            if (ethRet->addr[b] != 0xFF) allFF = false;
        }
        if (allZero || allFF) continue; // empty slot or broadcast

        WolHost host;
        host.ip = IPAddress(ipRet->addr);
        host.mac = formatMac(ethRet->addr);
        found.push_back(host);
    }
    return found;
}

/** Nudge the stack so hosts appear in the ARP table, then read it. */
std::vector<WolHost> scanHosts() {
    displayTextLine("Scanning LAN..");
    WiFiUDP udp;
    if (udp.begin(0)) {
        // A broadcast to a port nobody listens on still forces the stack to
        // resolve the subnet; replies and existing entries populate the table.
        IPAddress broadcast = currentBroadcast();
        uint8_t poke = 0;
        udp.beginPacket(broadcast, 9);
        udp.write(&poke, 1);
        udp.endPacket();
        udp.stop();
    }
    vTaskDelay(pdMS_TO_TICKS(1500));
    return arpHosts();
}

void sendToMac(const uint8_t mac[6]) {
    if (WiFi.status() != WL_CONNECTED) {
        displayError("Not on a network", true);
        return;
    }

    IPAddress broadcast = currentBroadcast();
    bool ok = sendMagicPacket(mac);

    drawMainBorderWithTitle("Wake on LAN");
    tft.setTextSize(FP);
    padprintln("MAC: " + formatMac(mac));
    padprintln("To : " + broadcast.toString() + ":" + String(kDefaultPort));
    padprintln("");
    if (ok) displaySuccess("Magic packet sent", true);
    else displayError("Send failed", true);
}

void manualMac() {
    String typed = keyboard("", 17, "MAC (AA:BB:CC:DD:EE:FF)");
    if (typed.length() == 0 || typed == "\x1B") return;

    uint8_t mac[6];
    if (!parseMac(typed.c_str(), mac)) {
        displayError("Invalid MAC", true);
        return;
    }
    sendToMac(mac);
}

void pickFromScan() {
    if (!ensureStaConnected()) return;

    std::vector<WolHost> hosts = scanHosts();
    if (hosts.empty()) {
        displayError("No hosts in ARP table", true);
        return;
    }

    std::vector<Option> hostOptions;
    for (const WolHost &host : hosts) {
        String label = host.mac;
        hostOptions.push_back({label.c_str(), [host]() {
                                   uint8_t mac[6];
                                   if (!parseMac(host.mac.c_str(), mac)) {
                                       displayError("Bad MAC from table", true);
                                       return;
                                   }
                                   sendToMac(mac);
                               }});
    }
    hostOptions.push_back({"Back", []() { returnToMenu = true; }});
    addOptionToMainMenu();
    loopOptions(hostOptions, MENU_TYPE_SUBMENU, "Pick host");
}

} // namespace

void wolMenu() {
    options = {
        {"Pick from LAN scan", pickFromScan},
        {"Enter MAC manually", manualMac },
        {"Back",              []() { returnToMenu = true; }},
    };
    addOptionToMainMenu();
    loopOptions(options, MENU_TYPE_SUBMENU, "Wake on LAN");
}

} // namespace wol

#endif // LITE_VERSION
