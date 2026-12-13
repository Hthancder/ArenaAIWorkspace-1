#include "ArduinoJson.h"
#include <cassert>
#include <cstdio>
#include "modules/wol/wol_hosts.h"
using namespace wolhosts;

int fails = 0;
void ck(bool ok, const char *what) { if (!ok) { printf("  FAIL %s\n", what); fails++; } }

int main() {
    // isValidName
    ck(isValidName("desktop", 7), "desktop hop le");
    ck(!isValidName("", 0), "rong bi tu choi");
    ck(!isValidName("my pc", 5), "co dau cach bi tu choi");
    ck(!isValidName("aaaaaaaaaaaaaaaaaaaaa", 21), "qua 20 ky tu bi tu choi");
    ck(!isValidName("aabbccddeeff", 12), "giong MAC bi tu choi");
    ck(!isValidName("AA:BB:CC:DD:EE:FF", 17), "MAC day du bi tu choi");
    ck(isValidName("nas-1", 5), "gach ngang duoc phep");
    ck(isValidName("pc_2", 4), "gach duoi duoc phep");
    ck(!isValidName("may tinh", 8), "tieng Viet co dau cach bi tu choi");

    // normalize
    char n[24]; normalizeName("MyPC", n, sizeof(n));
    ck(strcmp(n, "mypc") == 0, "lowercase dung");

    // setHost lan dau
    bool replaced = false;
    String json = setHost(String("[]"), "desktop", "AA:BB:CC:DD:EE:FF", replaced);
    ck(!replaced, "them moi khong phai thay the");
    Host h[kMaxHosts];
    uint8_t c = parseHosts(json.c_str(), h, kMaxHosts);
    ck(c == 1, "luu duoc 1 may");
    ck(strcmp(h[0].name, "desktop") == 0 && strcmp(h[0].mac, "AA:BB:CC:DD:EE:FF") == 0, "noi dung dung");

    // them may thu 2, sap xep theo ten
    json = setHost(json, "nas", "11:22:33:44:55:66", replaced);
    json = setHost(json, "alpha", "AA:AA:AA:AA:AA:AA", replaced);
    c = parseHosts(json.c_str(), h, kMaxHosts);
    ck(c == 3, "luu 3 may");
    ck(strcmp(h[0].name, "alpha") == 0 && strcmp(h[1].name, "desktop") == 0 && strcmp(h[2].name, "nas") == 0,
       "sap xep theo ten");

    // thay the MAC cua cung ten
    json = setHost(json, "desktop", "BB:BB:BB:BB:BB:BB", replaced);
    ck(replaced, "thay the dung co bao");
    c = parseHosts(json.c_str(), h, kMaxHosts);
    ck(c == 3, "thay the khong lam tang so luong");
    char mac[18];
    ck(findHost(h, c, "desktop", mac, sizeof(mac), false) && strcmp(mac, "BB:BB:BB:BB:BB:BB") == 0, "MAC moi co hieu luc");

    // day danh sach
    for (int i = 0; i < 5; i++) { char nm[8]; snprintf(nm, sizeof(nm), "m%d", i); json = setHost(json, nm, "CC:CC:CC:CC:CC:CC", replaced); }
    c = parseHosts(json.c_str(), h, kMaxHosts);
    ck(c == kMaxHosts, "day danh sach dung gioi han 8");
    String before = json;
    json = setHost(json, "overflow", "DD:DD:DD:DD:DD:DD", replaced);
    ck(json == before, "them khi day thi khong doi gi");

    // xoa
    json = removeHost(json, "nas");
    c = parseHosts(json.c_str(), h, kMaxHosts);
    ck(c == kMaxHosts - 1, "xoa giam so luong");
    String same = removeHost(json, "khongtontai");
    ck(same == json, "xoa ten khong co thi khong doi");

    // /wake khong tham so khi chi co 1 may
    Host one[1]; snprintf(one[0].name, sizeof(one[0].name), "desktop"); snprintf(one[0].mac, sizeof(one[0].mac), "AA:BB:CC:DD:EE:FF");
    ck(findHost(one, 1, "", mac, sizeof(mac), true) && strcmp(mac, "AA:BB:CC:DD:EE:FF") == 0, "1 may thi /wake duoc");
    ck(!findHost(h, kMaxHosts, "", mac, sizeof(mac), true), "nhieu may thi /wake tu choi");

    // JSON hong khong lam sap
    ck(parseHosts("{{{rac", h, kMaxHosts) == 0, "JSON hong tra 0");
    ck(parseHosts("", h, kMaxHosts) == 0, "rong tra 0");
    ck(parseHosts(nullptr, h, kMaxHosts) == 0, "null tra 0");

    // entry thieu truong / MAC sai do dai bi bo qua
    String bad = String("[{\"name\":\"ok\",\"mac\":\"AA:BB:CC:DD:EE:FF\"},"
                        "{\"name\":\"shortmac\",\"mac\":\"AA:BB\"},"
                        "{\"name\":\"\",\"mac\":\"AA:BB:CC:DD:EE:FF\"},"
                        "{\"name\":\"dup\",\"mac\":\"11:11:11:11:11:11\"},"
                        "{\"name\":\"dup\",\"mac\":\"22:22:22:22:22:22\"}]");
    c = parseHosts(bad.c_str(), h, kMaxHosts);
    ck(c == 2, "entry xau bi bo qua, ten trung giu cai dau");
    ck(strcmp(h[1].name, "dup") == 0 && strcmp(h[1].mac, "11:11:11:11:11:11") == 0, "ten trung giu MAC dau tien");

    // danh sach cho Telegram
    String list = formatHostList(one, 1, "desktop");
    ck(list.s.find("> desktop") != std::string::npos, "danh dau may mac dinh");
    ck(list.s.find("/wake to wake it") != std::string::npos, "1 may thi huong dan /wake");
    String empty = formatHostList(nullptr, 0, "");
    ck(empty.s.find("No machines saved") != std::string::npos, "ruong thi huong dan them");

    printf(fails ? "CO %d LOI\n" : "TAT CA TEST DANH SACH MAY PASS\n", fails);
    return fails ? 1 : 0;
}
