#include <cstdio>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include "modules/wol/wol_hosts.h"
using namespace wolhosts;
// sao chép nguyên văn
// Copied verbatim from telegram_wol.cpp (same logic, formatted for the linter).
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
void commandArgument(const char *text, char *out, size_t outSize) {
    if (out == nullptr || outSize == 0) return;
    out[0] = '\0';
    if (text == nullptr) return;
    const char *p = text; bool skippedCommand = false;
    while (*p) {
        while (*p == ' ') p++;
        if (!*p) break;
        const char *start = p;
        while (*p && *p != ' ') p++;
        if (!skippedCommand) { skippedCommand = true; continue; }
        size_t len = (size_t)(p - start);
        if (len >= outSize) len = outSize - 1;
        memcpy(out, start, len); out[len] = '\0';
        return;
    }
}
int fails = 0;
void ck(bool ok, const char *w) { if (!ok) { printf("  FAIL: %s\n", w); fails++; } }

// mo phong quyet dinh cua handleCommand
std::string decide(const char *text, const char *hostsJson, const char *defHost) {
    char cmd[24]; parseCommand(text, cmd, sizeof(cmd));
    if (strcmp(cmd, "wake") == 0) {
        char arg[21]; commandArgument(text, arg, sizeof(arg));
        if (arg[0] && strchr(arg, ':')) return std::string("gui toi MAC ") + arg;
        char name[21]; normalizeName(arg, name, sizeof(name));
        Host hosts[kMaxHosts];
        uint8_t count = parseHosts(hostsJson, hosts, kMaxHosts);
        if (!name[0]) {
            if (defHost && defHost[0]) snprintf(name, sizeof(name), "%s", defHost);
            else if (count == 1) snprintf(name, sizeof(name), "%s", hosts[0].name);
            else return "liet ke may (khong doan bua)";
        }
        char mac[18];
        if (!findHost(hosts, count, name, mac, sizeof(mac), true))
            return std::string("khong co may '") + name + "'";
        return std::string("gui toi ") + name + " (" + mac + ")";
    }
    if (strcmp(cmd, "hosts") == 0) {
        Host hosts[kMaxHosts];
        uint8_t c = parseHosts(hostsJson, hosts, kMaxHosts);
        return std::string("danh sach ") + std::to_string(c) + " may";
    }
    if (strcmp(cmd, "status") == 0) return "bao suc khoe";
    if (strcmp(cmd, "help") == 0 || strcmp(cmd, "start") == 0) return "gui huong dan";
    if (cmd[0]) return "lenh la";
    return "<im lang>";
}
int main() {
    const char *two = "[{\"name\":\"desktop\",\"mac\":\"AA:BB:CC:DD:EE:FF\"},{\"name\":\"nas\",\"mac\":\"11:22:33:44:55:66\"}]";
    const char *one = "[{\"name\":\"desktop\",\"mac\":\"AA:BB:CC:DD:EE:FF\"}]";
    const char *none = "[]";

    ck(decide("/wake desktop", two, "") == "gui toi desktop (AA:BB:CC:DD:EE:FF)", "/wake <ten> chay");
    ck(decide("/wake nas", two, "") == "gui toi nas (11:22:33:44:55:66)", "/wake may thu 2");
    ck(decide("/wake DESKTOP", two, "") == "gui toi desktop (AA:BB:CC:DD:EE:FF)", "ten khong phan biet hoa thuong");
    ck(decide("/wake", two, "nas") == "gui toi nas (11:22:33:44:55:66)", "/wake khong tham so dung mac dinh");
    ck(decide("/wake", two, "") == "liet ke may (khong doan bua)", "nhieu may + khong mac dinh thi liet ke");
    ck(decide("/wake", one, "") == "gui toi desktop (AA:BB:CC:DD:EE:FF)", "1 may thi /wake duoc luon");
    ck(decide("/wake", none, "") == "liet ke may (khong doan bua)", "chua co may nao thi liet ke");
    ck(decide("/wake khongtontai", two, "") == "khong co may 'khongtontai'", "ten sai bao ro");
    ck(decide("/wake@MyBot desktop", two, "").find("desktop") != std::string::npos, "@TenBot van hieu");
    ck(decide("/wake desktop", two, "").find("MAC") == std::string::npos, "khong con phai dung MAC");
    ck(decide("/hosts", two, "") == "danh sach 2 may", "/hosts that su liet ke");
    ck(decide("/status", two, "") == "bao suc khoe", "/status van chay");
    ck(decide("chao ban", two, "") == "<im lang>", "chu thuong im lang");

    printf(fails ? "CO %d LOI\n" : "TAT CA TEST LENH PASS (%d kiem tra)\n", fails ? fails : 13);
    return fails ? 1 : 0;
}
