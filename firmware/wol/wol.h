#ifndef __WIFI_WOL_H__
#define __WIFI_WOL_H__
#if !defined(LITE_VERSION)

#include <Arduino.h>
#include <WiFi.h>
#include <vector>

/**
 * Wake-on-LAN for hosts reachable from this board.
 *
 * The board has no Ethernet jack, so a magic packet goes out over the Wi-Fi STA
 * interface as a UDP broadcast. That reaches every device on the same L2 segment
 * as the access point, which is the only place a WoL packet can work anyway.
 *
 * Entry point for the menu: wolMenu().
 */
namespace wol {

/** Default UDP port. 9 is the discard port and the usual WoL port; 7 also works. */
constexpr uint16_t kDefaultPort = 9;

/** Magic packet size: 6 x 0xFF + the target MAC repeated 16 times. */
constexpr size_t kMagicPacketLen = 102;

/**
 * Parse a MAC written as "AA:BB:CC:DD:EE:FF", "aa-bb-cc-dd-ee-ff" or
 * "aabbccddeeff".
 *
 * @return false when the string is not exactly six hex octets. A malformed
 *         string is rejected rather than padded, so a typo cannot broadcast a
 *         packet for the wrong machine.
 */
bool parseMac(const char *text, uint8_t out[6]);

/** Build the 102-byte magic packet for one MAC. */
void buildMagicPacket(const uint8_t mac[6], uint8_t out[kMagicPacketLen]);

/**
 * Broadcast the magic packet.
 *
 * @param repeat How many times to send it. Some NICs drop the first frame.
 * @param port   UDP port, 9 by default.
 * @return true when at least one datagram was accepted by the stack.
 */
bool sendMagicPacket(const uint8_t mac[6], uint8_t repeat = 3, uint16_t port = kDefaultPort);

/** Broadcast address for the current STA connection (ip | ~mask). */
IPAddress currentBroadcast();

/** Render six octets as the canonical "AA:BB:CC:DD:EE:FF". */
String formatMac(const uint8_t mac[6]);

/** One machine seen in the ARP table of the network this board joined. */
struct WolHost {
    IPAddress ip;
    String mac;
};

/**
 * Read the ARP table without touching the display or delaying.
 *
 * Used by the WebUI to offer a picker of hosts already seen, and by the menu
 * after a scan. Returns an empty vector when the board is not on a STA link.
 * Entries can be stale: ARP knows everyone we talked to, not who is awake.
 */
std::vector<WolHost> arpHosts();

/** Menu: pick a host, send the packet, report the result. */
void wolMenu();

} // namespace wol

#endif // LITE_VERSION
#endif
