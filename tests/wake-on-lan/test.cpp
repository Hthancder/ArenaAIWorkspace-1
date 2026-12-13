#include "stubs.h"
#include <cassert>
#include <iostream>
#include <vector>

// --- môi trường giả ---
static uint32_t g_ip = 0, g_mask = 0;
static std::vector<std::vector<uint8_t>> g_sent;
static uint32_t g_dstIp = 0; static uint16_t g_dstPort = 0;
struct WiFiUdpMock {
    std::vector<uint8_t> buf; uint32_t dst = 0; uint16_t port = 0;
    bool begin(uint16_t) { return true; }
    void stop() {}
    void beginPacket(IPAddress ip, uint16_t p) { dst = ip.b[0] | (ip.b[1]<<8) | (ip.b[2]<<16) | ((uint32_t)ip.b[3]<<24); port = p; buf.clear(); }
    size_t write(const uint8_t *d, size_t n) { buf.insert(buf.end(), d, d + n); return n; }
    int endPacket() { g_sent.push_back(buf); g_dstIp = dst; g_dstPort = port; return 1; }
};
#define WiFiUDP WiFiUdpMock
struct WiFiMock {
    IPAddress localIP() const { return IPAddress(g_ip); }
    IPAddress subnetMask() const { return IPAddress(g_mask); }
} WiFi;
static void vTaskDelay(int) {}
#define pdMS_TO_TICKS(x) (x)
constexpr uint16_t kDefaultPort = 9;
constexpr size_t kMagicPacketLen = 102;

#include "logic.inc"

// IP/port của packet cuối, để kiểm tra gửi đúng chỗ
static std::string lastDst() { return IPAddress(g_dstIp).toString() + ":" + std::to_string(g_dstPort); }

int main() {
    // 1) parse MAC: 3 định dạng hợp lệ
    uint8_t mac[6];
    assert(parseMac("AA:BB:CC:DD:EE:FF", mac));
    assert(mac[0]==0xAA && mac[1]==0xBB && mac[5]==0xFF);
    assert(parseMac("aa-bb-cc-dd-ee-ff", mac));
    assert(mac[0]==0xAA);
    assert(parseMac("aabbccddeeff", mac));
    assert(mac[5]==0xFF);
    assert(parseMac(" AA:BB:CC:DD:EE:FF ", mac));   // khoảng trắng thừa
    std::cout << "parse MAC: 4 dang OK\n";

    // 2) parse MAC: đầu vào hỏng phải bị từ chối (không gửi packet rác)
    const char *bad[] = {"", "AA:BB:CC", "GG:BB:CC:DD:EE:FF", "AA:BB:CC:DD:EE:FFFF",
                         "AA:BB:CC:DD:EE", "AA:BB:CC:DD:EE:F", ": : : : : :", nullptr};
    for (auto b : bad) assert(!parseMac(b, mac));
    std::cout << "parse MAC: 8 truong hop hong bi tu choi\n";

    // 3) magic packet đúng 102 byte, đúng cấu trúc
    uint8_t pkt[102];
    uint8_t target[6] = {0x11,0x22,0x33,0x44,0x55,0x66};
    buildMagicPacket(target, pkt);
    for (int i = 0; i < 6; i++) assert(pkt[i] == 0xFF);
    for (int r = 0; r < 16; r++)
        for (int b = 0; b < 6; b++) assert(pkt[6 + r*6 + b] == target[b]);
    std::cout << "magic packet: 6xFF + 16xMAC = 102 byte OK\n";

    // 4) broadcast tính từ IP + mask (đây là lỗi hay gặp: 255.255.255.255 bị chặn)
    g_ip = (uint32_t)192 | (168<<8) | (1<<16) | (50<<24);
    g_mask = 0x00FFFFFF;  // 255.255.255.0
    assert(currentBroadcast().toString() == "192.168.1.255");
    g_ip = (uint32_t)10 | (0<<8) | (0<<16) | (5<<24);
    g_mask = 0x0000FFFF;  // 255.255.0.0
    assert(currentBroadcast().toString() == "10.0.255.255");
    g_ip = (uint32_t)172 | (16<<8) | (3<<16) | (200<<24);
    g_mask = 0x00FFFFFF;  // /24
    assert(currentBroadcast().toString() == "172.16.3.255");
    std::cout << "broadcast: /24, /16 deu dung OK\n";

    // 5) gửi: đúng số lần, đúng cổng mặc định 9, payload 102 byte
    g_sent.clear();
    assert(sendMagicPacket(target, 3, kDefaultPort));
    assert(g_sent.size() == 3);                       // repeat mặc định
    for (auto &p : g_sent) assert(p.size() == 102);
    assert(lastDst() == "172.16.3.255:9");
    std::cout << "send: 3 lan, cong 9, 102 byte, toi " << lastDst() << " OK\n";

    // 6) đổi cổng và số lần
    g_sent.clear();
    sendMagicPacket(target, 1, 7);
    assert(g_sent.size() == 1);
    assert(lastDst() == "172.16.3.255:7");
    std::cout << "send: cong 7, 1 lan OK\n";

    std::cout << "ALL WOL TESTS PASSED\n";
    return 0;
}
