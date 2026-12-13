// Mô phỏng route POST /wol/hosts bằng chính các hàm thật trong wol_hosts.cpp,
// để kiểm tra chuỗi hành động save -> default -> delete.
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include "modules/wol/wol_hosts.h"
using namespace wolhosts;

int fails = 0;
void ck(bool ok, const char *w) { if (!ok) { printf("  FAIL: %s\n", w); fails++; } }

struct Cfg { std::string hosts = "[]"; std::string def; };
// Abridged copy of wol::parseMac; the canonical one is covered by wake-on-lan.
bool parseMac(const char *t, uint8_t out[6]) {
    auto hex = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    uint8_t octets[6];
    int count = 0;
    const char *p = t;
    while (*p == ' ' || *p == '\t') p++;
    while (true) {
        while (*p == ':' || *p == '-' || *p == ' ' || *p == '\t') p++;
        if (!*p) break;
        if (count >= 6) return false;
        int high = hex(*p++);
        if (high < 0) return false;
        int low = hex(*p++);
        if (low < 0) return false;
        octets[count++] = (uint8_t)((high << 4) | low);
    }
    if (count != 6) return false;
    memcpy(out, octets, 6);
    return true;
}
std::string formatMac(const uint8_t m[6]) { char b[18]; snprintf(b,sizeof(b),"%02X:%02X:%02X:%02X:%02X:%02X",m[0],m[1],m[2],m[3],m[4],m[5]); return b; }

// route "save"
std::string routeSave(Cfg &c, const char *nameRaw, const char *macRaw) {
    char n[kMaxNameLen+1]; normalizeName(nameRaw, n, sizeof(n));
    if (!isValidName(n, strlen(n))) return "400 ten khong hop le";
    uint8_t m[6]; if (!parseMac(macRaw, m)) return "400 MAC sai";
    bool replaced = false;
    String before = c.hosts.c_str();
    String updated = setHost(before, n, formatMac(m).c_str(), replaced);
    if (updated == before && !replaced) return "409 danh sach day";
    c.hosts = updated.c_str();
    return replaced ? "200 cap nhat" : "200 them moi";
}
std::string routeDelete(Cfg &c, const char *nameRaw) {
    char n[kMaxNameLen+1]; normalizeName(nameRaw, n, sizeof(n));
    String before = c.hosts.c_str();
    String updated = removeHost(before, n);
    if (updated == before) return "404 khong co";
    if (c.def == n) c.def.clear();
    c.hosts = updated.c_str();
    return "200 da xoa";
}
std::string routeDefault(Cfg &c, const char *nameRaw) {
    char n[kMaxNameLen+1]; normalizeName(nameRaw, n, sizeof(n));
    if (n[0]) {
        Host h[kMaxHosts]; uint8_t cnt = parseHosts(c.hosts.c_str(), h, kMaxHosts);
        char mac[18];
        if (!findHost(h, cnt, n, mac, sizeof(mac), false)) return "404 khong co may";
    }
    c.def = n;
    return n[0] ? "200 dat mac dinh" : "200 xoa mac dinh";
}
int main() {
    Cfg c;
    ck(routeSave(c, "Desktop", "AA:BB:CC:DD:EE:FF") == "200 them moi", "them may moi");
    ck(routeSave(c, "desktop", "AA:BB:CC:DD:EE:FF") == "200 cap nhat", "cung ten thi cap nhat");
    ck(routeSave(c, "", "AA:BB:CC:DD:EE:FF") == "400 ten khong hop le", "ten rong bi tu choi");
    ck(routeSave(c, "a b", "AA:BB:CC:DD:EE:FF") == "400 ten khong hop le", "ten co dau cach bi tu choi");
    ck(routeSave(c, "nas", "sai-mac") == "400 MAC sai", "MAC sai bi tu choi");
    ck(routeSave(c, "nas", "11:22:33:44:55:66") == "200 them moi", "them may thu 2");
    ck(routeDefault(c, "nas") == "200 dat mac dinh", "dat mac dinh");
    ck(c.def == "nas", "mac dinh luu dung");
    ck(routeDefault(c, "khongtontai") == "404 khong co may", "mac dinh phai la may co that");
    ck(routeDelete(c, "nas") == "200 da xoa", "xoa may");
    ck(c.def.empty(), "xoa may dang lam mac dinh thi mac dinh cung bi xoa");
    ck(routeDelete(c, "nas") == "404 khong co", "xoa lan 2 bao khong co");
    // day danh sach
    for (int i = 0; i < 10; i++) { char nm[8]; snprintf(nm, sizeof(nm), "m%d", i); routeSave(c, nm, "CC:CC:CC:CC:CC:CC"); }
    ck(routeSave(c, "them", "CC:CC:CC:CC:CC:CC") == "409 danh sach day", "day thi bao 409");
    ck(routeDefault(c, "") == "200 xoa mac dinh", "xoa mac dinh duoc");
    Host h[kMaxHosts]; uint8_t cnt = parseHosts(c.hosts.c_str(), h, kMaxHosts);
    ck(cnt == (uint8_t)kMaxHosts, "khong bao gio vuot 8 may");
    printf(fails ? "CO %d LOI\n" : "TAT CA TEST ROUTE PASS\n", fails);
    return fails ? 1 : 0;
}
