# Wake-on-LAN: tra cứu đầy đủ + hướng làm trong Bruce

Tài liệu này trả lời 4 câu: WoL là gì và chạy được trong điều kiện nào, repo/mã
nguồn nào đáng tham khảo, vượt CGNAT bằng cách nào, và bot Telegram làm ra sao.
Cuối cùng là phần "làm trong Bruce thì phải sửa những đâu" — dựa trên việc **đọc
mã nguồn thật** của repo này, không phải phỏng đoán.

---

## 1. WoL là gì (phần cốt lõi, đủ để tự viết)

Magic packet = **102 byte**:

```
6 byte 0xFF  +  MAC của máy đích lặp 16 lần (= 96 byte)
```

Gửi dưới dạng **UDP** tới **địa chỉ broadcast** của mạng LAN, cổng **9**
(cổng 7 và cổng 0 cũng gặp, một số NIC nhận cổng bất kỳ). Card mạng chỉ **quét
chuỗi byte** trong payload, không phân tích gói tin — nên gửi broadcast hay
unicast đều được, miễn là tới đúng card.

Ví dụ có SecureOn (một số mainboard doanh nghiệp): thêm **6 byte mật khẩu** sau
cùng → 108 byte [1](https://github.com/a7md0/WakeOnLan).

**Ba điều kiện bắt buộc, thiếu một là không thức được máy:**

| # | Điều kiện | Ghi chú |
|---|---|---|
| 1 | Máy đích nối **cáp Ethernet** | WoL qua Wi-Fi gần như không có trên desktop [2](https://www.xda-developers.com/i-built-an-esp32-wake-on-lan-button-and-i-stopped-leaving-my-gaming-pc-on-all-day/) |
| 2 | BIOS/UEFI: bật **Wake on LAN / Power On By PCI-E**, **tắt ErP** | ErP cắt điện card mạng khi máy tắt → không ai nghe được packet [3](https://windowsforum.com/news/esp32-wake-on-lan-button-for-windows-10-and-11-wiring-and-setup-tips.454374/) |
| 3 | Windows: NIC → Advanced → **Wake on Magic Packet = Enabled**; Power Management → **Allow this device to wake** | "Wake on Pattern Match" là cơ chế **khác**, bật nó không thay thế được [4](https://learn.microsoft.com/en-us/windows-hardware/drivers/network/wake-on-magic-packet) |

Thêm một cái bẫy rất hay gặp: **Fast Startup** (Windows "khởi động nhanh"). Khi
bật, "Shutdown" thực chất là hibernation → WoL **không** đánh thức được từ trạng
thái đó. Microsoft chỉ hỗ trợ WoL từ **S3 (sleep)** và **S4 (hibernate)**, không
từ S5 cổ điển [5](https://learn.microsoft.com/en-us/windows-hardware/drivers/network/wake-on-magic-packet) [2](https://www.xda-developers.com/i-built-an-esp32-wake-on-lan-button-and-i-stopped-leaving-my-gaming-pc-on-all-day/).

> Nói ngắn: nếu PC không thức được bằng một app WoL bất kỳ trong LAN, thì firmware
> ESP32 cũng không làm được. Luôn thử bằng điện thoại + app WoL trước.

### Mã tối thiểu (đã biên dịch + test trong phiên này)

```cpp
// MAC: nhận "AA:BB:CC:DD:EE:FF", "aa-bb-cc-dd-ee-ff", "aabbccddeeff".
// Trả về false nếu thiếu/thừa/không phải hex — KHÔNG đoán, không gửi packet rác.
static bool macFromString(const char *s, uint8_t out[6]) {
    uint8_t tmp[6]; int n = 0; const char *p = s;
    auto hex = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    while (*p) {
        if (n >= 6) return false;              // octet thứ 7 => chuỗi sai
        while (*p == ':' || *p == '-' || *p == ' ') p++;
        if (!*p) break;
        int hi = hex(*p++); if (hi < 0) return false;
        int lo = hex(*p++); if (lo < 0) return false;
        tmp[n++] = (uint8_t)((hi << 4) | lo);
    }
    if (n != 6) return false;
    memcpy(out, tmp, 6);
    return true;
}

static void buildMagicPacket(const uint8_t mac[6], uint8_t out[102]) {
    memset(out, 0xFF, 6);
    for (int i = 0; i < 16; i++) memcpy(&out[6 + i * 6], mac, 6);
}

// Gửi: UDP broadcast tới (ip | ~mask):9, lặp 3 lần cách nhau 100 ms.
// 255.255.255.255 bị nhiều router chặn => luôn tính broadcast của subnet.
```

Đã test trên máy tính: 3 định dạng MAC đọc đúng, 4 trường hợp hỏng bị từ chối
(`"AA:BB:CC"`, `""`, `"GG:..."`, `"AA:BB:CC:DD:EE:FFFF"`), packet đúng 102 byte
với 16 lần MAC kết thúc ở byte 101. Lỗi "MAC thừa ký tự vẫn được nhận" do test
bắt được và đã sửa trước khi đưa vào đây.

---

## 2. Repo / mã nguồn tham khảo

Xếp theo mức độ hữu ích cho trường hợp của bạn.

### 2.1 Thư viện magic packet (nhỏ, đọc 5 phút là hiểu)

| Repo | Nội dung | Đáng lấy gì |
|---|---|---|
| [a7md0/WakeOnLan](https://github.com/a7md0/WakeOnLan) | ESP8266/ESP32, có SecureOn, đổi cổng, `setRepeat(n, ms)` | Cách tính broadcast `~mask \| ip`, cách parse MAC 3 định dạng. **Chú ý bug**: hàm `generateMagicPacket()` ghi lệch 1 octet (dùng `(i+1)*size` cho cả 6 byte 0xFF) — đừng copy nguyên [1](https://github.com/a7md0/WakeOnLan) |
| [snargledorf/WakeOnLan-Arduino](https://github.com/snargledorf/WakeOnLan-Arduino) | Bản Arduino cổ điển | Tối giản, chỉ để đối chiếu |

### 2.2 Firmware ESP32 hoàn chỉnh (có UI/MQTT/Telegram)

| Repo | Có gì | Ghi chú |
|---|---|---|
| [wakedesk/wakedesk-esp32](https://github.com/wakedesk/wakedesk-esp32) | ESP32 + Telegram + Tailscale, **nêu rõ chạy sau CGNAT**, có web UI LAN, agent trên PC để shutdown/sleep, cảnh báo | Đầy đủ nhất về mặt "sản phẩm". Có runbook BIOS/Windows từng bước [6](https://github.com/wakedesk/wakedesk-esp32) |
| [Jonathan0823/esp32-wake-on-lan-remote](https://github.com/Jonathan0823/esp32-wake-on-lan-remote) | Telegram + MQTT + dashboard, `/wake` có bước xác nhận, TCP probe kiểm tra PC đã lên chưa | Cấu trúc lệnh bot gọn, dễ bắt chước [7](https://github.com/Jonathan0823/esp32-wake-on-lan-remote) |
| [sergio-isidoro/Wake-on-LAN_ESP32](https://github.com/sergio-isidoro/Wake-on-LAN_ESP32) | MQTT + OTA + portal cấu hình + **W5500 LAN dự phòng** + ping sau khi đánh thức | Mẫu tốt cho "ping để biết máy đã lên" [8](https://github.com/sergio-isidoro/Wake-on-LAN_ESP32) |
| [minusleen/esp32-wol](https://github.com/minusleen/esp32-wol) | ESP32-S3 web button, **gửi unicast tới router MikroTik** rồi router NAT sang PC ở subnet khác + static ARP | Đúng bài toán "PC ở subnet khác" [9](https://github.com/minusleen/esp32-wol) |
| [Filipeno/esp32-wol-telegram](https://github.com/Filipeno/esp32-wol-telegram) | Telegram tiếng Séc/Việt-hoá dễ đọc, có `/wake` báo "PC lên trong 90 s", OTA qua Wi-Fi | Cách viết thông báo trạng thái [10](https://github.com/Filipeno/esp32-wol-telegram) |
| [oldregime/esp32-wake-on-lan-telegram](https://github.com/oldregime/esp32-wake-on-lan-telegram) | Nhiều thiết bị, allowlist, log LittleFS, thống kê | Mẫu lưu cấu hình nhiều máy [11](https://github.com/oldregime/esp32-wake-on-lan-telegram) |
| [lanuzadev/wol](https://github.com/lanuzadev/wol) | Sketch + hướng dẫn tiếng Tây Ban Nha rất chi tiết, `/id` để lấy chat ID | Quy trình "ghép bot" rõ ràng [12](https://github.com/lanuzadev/wol) |

### 2.3 Bot Telegram chạy trên máy khác (không cần ESP32)

| Repo | Nội dung |
|---|---|
| [t0mer/wolbot](https://github.com/t0mer/wolbot) | Python, long-polling **không mở cổng nào**, `fping` kiểm tra online, Docker/systemd. Cảnh báo: Docker bridge **chặn broadcast** → phải `network_mode: host` [13](https://github.com/t0mer/wolbot) |
| [coppermilk/esp32_wol_telegrambot](https://github.com/coppermilk/esp32_wol_telegrambot) | .ino ngắn nhất để đọc hiểu luồng bot (đã đọc mã: 1 file, ~100 dòng) [14](https://github.com/coppermilk/esp32_wol_telegrambot) |

---

## 3. Vượt CGNAT — so sánh thật

**CGNAT là gì:** ISP đặt router nhà bạn sau một lớp NAT nữa. Router WAN nhận IP
kiểu `100.64.0.0/10` (hoặc IP riêng), khác IP công khai khi kiểm tra bằng
`curl ifconfig.me`. Hệ quả: **port forwarding trên router vô nghĩa** — gói tin từ
internet không bao giờ tới được router bạn [15](https://www.ip-trackers.com/blog/port-forwarding-not-working-cgnat).

Nhưng WoL còn khó hơn: magic packet là **broadcast lớp 2**. Broadcast **không đi
qua router**, không đi qua VPN lớp 3. Nên câu hỏi không phải "mở cổng nào" mà là
"**ai trong LAN sẽ bắn packet hộ mình**".

| Cách | Chạy sau CGNAT? | Cần gì | Hợp với ai |
|---|---|---|---|
| **Port forward UDP 9** | ❌ | IP công khai | Chỉ khi không bị CGNAT |
| **Tailscale** | ✅ (hole-punch, fallback DERP/443) | Cài app ở đầu client; một máy trong nhà làm *subnet router* | Bạn điều khiển cả hai đầu, muốn truy cập cả LAN [16](https://www.ssdnodes.com/learn/tailscale-instead-of-port-forwarding) |
| **Cloudflare Tunnel** | ✅ nhưng **chỉ HTTP/HTTPS** | `cloudflared` chạy trong nhà | **Không** dùng được để bắn UDP WoL trực tiếp [17](https://techfuelhq.com/networking/tailscale-vs-cloudflare-tunnel-2026/) |
| **WireGuard trên VPS** | ✅ | VPS có IP công khai | Cần kiểm soát hoàn toàn, không phụ thuộc dịch vụ [18](https://homelabaddiction.com/does-wireguard-require-port-forwarding-for-a-homelab-a-beginner-friendly-answer/) |
| **Bot Telegram / MQTT long-poll** | ✅ **tốt nhất cho thiết bị nhúng** | Broker/bot ở ngoài; thiết bị chỉ **gọi ra** | Thiết bị luôn bật, chỉ cần 1 chức năng [6](https://github.com/wakedesk/wakedesk-esp32) |
| **Router tự bắn hộ** (OpenWrt + etherwake) | ✅ | Router chạy OpenWrt | Đã có router "khôn" [19](https://www.makeuseof.com/i-can-wake-up-home-pc-from-anywhere-router-makes-it-possible/) |

### Nguyên tắc quan trọng nhất

> **Không mở cổng vào. Cho thiết bị tự gọi ra.**

Điện thoại bạn ở Hà Nội, PC ở nhà. Điện thoại gửi tin nhắn Telegram → server
Telegram → **ESP32 hỏi Telegram** (kết nối ra ngoài, CGNAT cho phép) → ESP32 bắn
magic packet trong LAN. Không cần IP công khai, không cần DDNS, không mở cổng nào
[6](https://github.com/wakedesk/wakedesk-esp32) [13](https://github.com/t0mer/wolbot).

### Bẫy cụ thể khi ở sau CGNAT

1. **Đừng dùng `255.255.255.255`.** Nhiều router chặn. Luôn tính
   `ip | ~mask` (ví dụ `192.168.1.255`). Thư viện a7md0 có `calculateBroadcastAddress()` vì lý do này [1](https://github.com/a7md0/WakeOnLan).
2. **VLAN / subnet khác = broadcast chết.** Nếu PC nằm ở subnet khác với ESP32
   (router phụ, IoT VLAN), phải làm như [minusleen/esp32-wol](https://github.com/minusleen/esp32-wol): gửi **unicast tới IP router** + `dst-nat` + **static ARP** để router vẫn biết đường tới PC khi PC đã tắt [9](https://github.com/minusleen/esp32-wol).
3. **Docker: broadcast không ra khỏi bridge.** Nếu chạy bot trong Docker phải
   `--network host`, nếu không bot báo "đã gửi" mà PC không lên [13](https://github.com/t0mer/wolbot).
4. **MQTT: đừng dùng retained cho lệnh wake.** Retain khiến mỗi lần ESP32
   reconnect lại phát lại lệnh → tự bật máy lúc nửa đêm. Dùng QoS 1, **không retain**
   [20](https://harshith.in/blog/waking-the-lab-esp32-mqtt-wol/).
5. **Lệnh cũ khi offline phải bỏ.** Nếu không, mất điện xong có điện lại là PC tự bật
   [6](https://github.com/wakedesk/wakedesk-esp32).

---

## 4. Bot Telegram trên ESP32 — làm thế nào

### Luồng tối thiểu (đã đọc mã thật của coppermilk)

```
setup():  WiFi → setCACert(TELEGRAM_ROOT) → calculateBroadcastAddress()
loop():   mỗi 5 s: getUpdates(offset) → với mỗi message:
              if (from_id != ALLOWED_ID) continue;   // chỉ chủ bot
              if (text == "/wol") sendMagicPacket(MAC);
```

Bốn điều bắt buộc:

| # | Việc | Lý do |
|---|---|---|
| 1 | **Allowlist `from_id`** | Ai biết tên bot cũng nhắn được. Không lọc ID = mở cửa cho người lạ bật/tắt máy bạn [14](https://github.com/coppermilk/esp32_wol_telegrambot) |
| 2 | **Long-polling (`getUpdates`)**, không webhook | Long-polling là kết nối **ra ngoài** ⇒ qua CGNAT được, không cần HTTPS server trong nhà [13](https://github.com/t0mer/wolbot) |
| 3 | **Pin root CA** của Telegram | Hiện `*.telegram.org` dùng chuỗi **GoDaddy Root CA G2 → GoDaddy TLS Root CA R1 → GoDaddy DV R1v1** (hết hạn 2037) [21](https://www.certpost.ai/status/telegram-certificate). `TELEGRAM_CERTIFICATE_ROOT` cũ trong nhiều sketch là **GoDaddy Class 2 CA** — đã hết hạn 2021 và **sẽ fail handshake**. Đừng `setInsecure()` [22](https://github.com/Seazer-x/ESP32-CAM-Video-Telegram/pull/1) |
| 4 | **Bỏ lệnh tồn khi khởi động** | Gọi `getUpdates(offset = last+1)` một lần và vứt kết quả, rồi mới xử lý lệnh mới [6](https://github.com/wakedesk/wakedesk-esp32) |

### Lệnh nên có

| Lệnh | Tác dụng |
|---|---|
| `/wake` | gửi magic packet (có bước xác nhận để tránh bấm nhầm) |
| `/status` | PC có online không (TCP probe tới 1 cổng thật sự mở, ví dụ 3389/445/47989) |
| `/ping` | ESP32 còn sống, RSSI, heap, uptime |
| `/list` `/wakeall` | nhiều máy |

TCP probe quan trọng hơn bạn tưởng: gửi packet thành công **không** có nghĩa PC đã
lên. Phải thử kết nối TCP vài chục giây sau đó rồi mới báo "PC đã lên"
[7](https://github.com/Jonathan0823/esp32-wake-on-lan-remote).

---

## 5. Làm trong Bruce: cần sửa những đâu (đã đọc mã repo này)

### Hiện trạng (đã kiểm chứng bằng grep trên mã nguồn)

| Kiểm tra | Kết quả |
|---|---|
| `wake on lan` / `magic packet` / `wol` trong `src/`, `include/`, `platformio.ini` | **0 hit** — Bruce chưa có WoL |
| Telegram trong `src/` | **0 hit** — chưa có bot |
| `WiFiUDP` đã dùng ở | `lan_auditor.cpp`, `lan_guard.cpp`, `napt_router.cpp`, `responder*.cpp`, `wids_csi_ftm.cpp`, `net_utils.cpp`, `wigle.cpp` |
| Hàm vào mạng LAN (STA) | `wifiConnectMenu(WIFI_STA)` — `src/core/wifi/wifi_common.h:23`, đã dùng ở `WifiMenu.cpp:103` |
| Lấy MAC + IP máy trong LAN | `esp_netif_get_handle_from_ifkey("WIFI_STA_DEF")` + `ARPScanner{netif}` — đúng cách menu đang làm ở `WifiMenu.cpp:102-107` (`arpScanHosts`), trả `std::vector<Host>` với `IPAddress ip; String mac;` (`scan_hosts.h:13`) |
| Điểm vào menu sẵn có | `WifiMenu::lanMenu()` (`src/core/menu_items/WifiMenu.cpp:191-203`) — đã có `ARP Scan Hosts`, `LAN IoT Auditor`, `Responder`, `NAPT Router`; **Wake on LAN nên đứng cùng danh sách này** |
| Board này có Ethernet W5500? | **Không** — `boards/dsolution-183-2mic/` chỉ có `interface.cpp` + panel; `ETH.netif()` trả null. Vì vậy `run_arp_scanner()` (bản dùng ETH) **không dùng được**, phải đi đường `arpScanHosts` của WiFi |
| TLS root CA có sẵn để pin | **không có** — phải thêm file cert (chỉ cần khi làm bot Telegram) |

### Đường đi trong menu (theo hướng "mở rộng menu sẵn có")

Vị trí thật trong mã: `WifiMenu::lanMenu()` (`WifiMenu.cpp:191`) đã là danh sách
phẳng các công cụ LAN. Thêm một dòng vào đó, không tạo menu cấp mới:

```
WiFi → LAN
   ├── ARP Scan Hosts        (đã có)
   ├── LAN IoT Auditor       (đã có)
   ├── Responder / NAPT…     (đã có)
   └── Wake on LAN           ← THÊM MỚI
         ├── Danh sách máy (từ ARP scan)  ← chọn máy = chọn MAC có thật
         ├── Nhập MAC thủ công
         ├── Gửi magic packet             ← lặp 3 lần, cách 100 ms
         ├── Kiểm tra sau khi gửi         ← TCP probe, báo "đã lên / chưa lên"
         └── Cấu hình (broadcast, cổng 9)
```

### Bốn điểm kỹ thuật phải xử lý trong code Bruce

1. **Không dùng `saveFile()` trong lúc gửi.** Đây chính là bài học từ task (h) của
   phiên trước: `isValidWebUISession()` gọi `saveFile()` (ghi LittleFS + copy SD)
   trên task AsyncWebServer làm máy đơ. Nếu thêm trang WOL vào WebUI thì **không**
   ghi file trong handler — lưu cấu hình một lần khi người dùng bấm Save.
2. **Phải `WiFi.mode(WIFI_STA)` và vào đúng mạng nhà.** Nhiều mục WiFi của Bruce
   chạy ở chế độ AP/ promiscuous; ở chế độ đó **không gửi được UDP ra LAN**.
   Dùng `wifiConnectMenu(WIFI_STA)` trước, kiểm tra `WiFi.status() == WL_CONNECTED`.
3. **Tính broadcast từ IP + subnet mask**, đừng hard-code `255.255.255.255`
   (bị chặn) và đừng hard-code `192.168.1.255` (mạng người dùng có thể `192.168.0.x`,
   `10.0.0.x`).
4. **Board này không có cổng Ethernet.** `ARPScanner` có 2 kiểu khởi tạo: bản
   `run_arp_scanner()` dùng `ETH.netif()` (dành cho board có W5500) và bản
   `ARPScanner{netif}` truyền netif vào. Board `dsolution-183-2mic` chỉ có WiFi,
   nên phải dùng netif `WIFI_STA_DEF` như `arpScanHosts()` đang làm — nếu gọi
   `run_arp_scanner()` sẽ không lấy được danh sách máy.
5. **Magic packet 102 byte dựng trong buffer tĩnh**, không `new`/`delete` mỗi lần
   gửi — board này 8 MB PSRAM nhưng vẫn nên tránh cấp phát trong vòng lặp UI.

### Bot Telegram trong Bruce: có nên không?

Được, nhưng có 3 việc thật phải làm, không phải "thêm thư viện là xong":

- **Chứng chỉ**: phải nhúng PEM của GoDaddy Root CA G2 (hết hạn 2037) và pin
  đúng host `api.telegram.org`. `TELEGRAM_CERTIFICATE_ROOT` trong các sketch cũ
  đã chết.
- **Token lưu ở đâu**: `bruce.conf` trên LittleFS — nhưng đây là **bí mật**; nếu
  WebUI cho xem file cấu hình thì token lộ. Nên lưu riêng, không hiện trong
  `/fs` list.
- **Vòng lặp nền**: Bruce đang có `taskInputHandler` + UI task. Polling Telegram
  phải là task riêng với stack đủ lớn cho TLS (~8 KB), **không** chạy trong task UI.
- **Không dùng chung radio với lúc đang spam WiFi** — cùng lý do đã ghi ở
  `WIFI-MENU-IA.md`: một card chỉ ở một kênh.

### Thứ tự làm đề xuất

1. **WoL thuần, trong LAN** (`WiFi → Wake on LAN`): chọn MAC từ ARP scan, gửi
   broadcast đúng subnet, TCP probe kiểm tra. Không cần TLS, không cần internet.
   Đây là 90% giá trị và làm được ngay.
2. Thêm **lưu nhiều máy** vào `bruce.conf` + màn hình chọn nhanh.
3. (Tuỳ chọn) **Bot Telegram** để điều khiển từ ngoài — chỉ khi bước 1 đã chạy đúng
   trên máy thật.
4. (Tuỳ chọn) **MQTT** nếu bạn đã có broker — nhẹ hơn Telegram (không cần TLS
   cert của Telegram), nhưng phải nhớ luật "QoS 1, không retain".

---

## 6. Checklist tự kiểm trên máy thật

Trước khi tin firmware, kiểm PC trước:

1. Điện thoại cài app WoL bất kỳ, **cùng Wi-Fi nhà**, gửi magic packet tới MAC
   card Ethernet → PC có lên không?
   - Không lên → lỗi ở PC/BIOS, không phải firmware. Kiểm ErP, Fast Startup,
     "Wake on Magic Packet", cáp Ethernet.
2. Từ máy tính khác trong LAN: `wakeonlan -i 192.168.x.255 AA:BB:CC:DD:EE:FF`
   → vẫn phải lên.
3. Chỉ khi (1) và (2) đều OK mới đổ lỗi cho Bruce.

Kiểm firmware:

```bash
# Trên một máy Linux cùng LAN, bắt gói để xem packet có ra đúng không
sudo tcpdump -i eth0 -n -X "udp dst port 9" | head -40
# Kỳ vọng: 102 byte, 6 byte ff ff ff ff ff ff, rồi MAC lặp 16 lần
```

---

## Nguồn

1. [a7md0/WakeOnLan — thư viện ESP32/ESP8266](https://github.com/a7md0/WakeOnLan)
2. [ESP32 WoL button — điều kiện BIOS/Windows](https://www.xda-developers.com/i-built-an-esp32-wake-on-lan-button-and-i-stopped-leaving-my-gaming-pc-on-all-day/)
3. [ESP32 WoL button: wiring & setup tips](https://windowsforum.com/news/esp32-wake-on-lan-button-for-windows-10-and-11-wiring-and-setup-tips.454374/)
4. [Microsoft: Wake on Magic Packet](https://learn.microsoft.com/en-us/windows-hardware/drivers/network/wake-on-magic-packet)
5. [Microsoft: wake capabilities / S3-S4](https://learn.microsoft.com/en-us/windows-hardware/drivers/network/wake-on-magic-packet)
6. [wakedesk/wakedesk-esp32 — Telegram + Tailscale sau CGNAT](https://github.com/wakedesk/wakedesk-esp32)
7. [Jonathan0823/esp32-wake-on-lan-remote](https://github.com/Jonathan0823/esp32-wake-on-lan-remote)
8. [sergio-isidoro/Wake-on-LAN_ESP32](https://github.com/sergio-isidoro/Wake-on-LAN_ESP32)
9. [minusleen/esp32-wol — unicast qua MikroTik + static ARP](https://github.com/minusleen/esp32-wol)
10. [Filipeno/esp32-wol-telegram](https://github.com/Filipeno/esp32-wol-telegram)
11. [oldregime/esp32-wake-on-lan-telegram](https://github.com/oldregime/esp32-wake-on-lan-telegram)
12. [lanuzadev/wol — hướng dẫn chi tiết](https://github.com/lanuzadev/wol)
13. [t0mer/wolbot — Python, long-polling, cảnh báo Docker bridge](https://github.com/t0mer/wolbot)
14. [coppermilk/esp32_wol_telegrambot](https://github.com/coppermilk/esp32_wol_telegrambot)
15. [CGNAT: vì sao port forwarding thất bại](https://www.ip-trackers.com/blog/port-forwarding-not-working-cgnat)
16. [Tailscale thay port forwarding](https://www.ssdnodes.com/learn/tailscale-instead-of-port-forwarding)
17. [Tailscale vs Cloudflare Tunnel 2026](https://techfuelhq.com/networking/tailscale-vs-cloudflare-tunnel-2026/)
18. [WireGuard có cần port forwarding?](https://homelabaddiction.com/does-wireguard-require-port-forwarding-for-a-homelab-a-beginner-friendly-answer/)
19. [Router bắn WoL hộ — OpenWrt + etherwake](https://www.makeuseof.com/i-can-wake-up-home-pc-from-anywhere-router-makes-it-possible/)
20. [ESP32 + MQTT + WoL: QoS 1, không retain](https://harshith.in/blog/waking-the-lab-esp32-mqtt-wol/)
21. [Chuỗi chứng chỉ hiện tại của telegram.org](https://www.certpost.ai/status/telegram-certificate)
22. [PR: bỏ setInsecure, pin root CA Telegram](https://github.com/Seazer-x/ESP32-CAM-Video-Telegram/pull/1)
23. [HP: laptop ngắt điện USB khi tắt hẳn, không bật được bằng USB](https://h30434.www3.hp.com/t5/Notebook-Hardware-and-Upgrade-Questions/Help-extending-the-power-button/td-p/9591424)
24. [WoL trên Windows 11: Sleep vs Shutdown, Modern Standby, đèn cổng LAN](https://windowsforum.com/news/how-to-set-up-wake-on-lan-in-windows-11-sleep-shutdown-and-remote-wake.453713/)
25. [Lenovo: bật máy khi cắm sạc (Power on with AC attached)](https://toolrom.com/how-to-turn-on-a-lenovo-laptop-without-power-button/)
26. [HP EliteBook: "Power on when AC detected"](https://h30434.www3.hp.com/t5/Business-Notebooks/EliteBook-wake-power-up-on-Thunderbolt-connection/td-p/8935372)
27. [HP 15s: không có mục power-on-AC](https://h30434.www3.hp.com/t5/Notebook-Boot-and-Lockup/Turn-on-laptop-pc-when-ac-plugged/td-p/9385216)
28. [Lenovo IdeaPad: không có power-on-AC](https://forums.lenovo.com/t5/Lenovo-IdeaPad-1xx-3xx-5xx-7xx-Edge-LaVie-Z-Flex-Laptops/Power-ON-when-AC-power-connected-IDEAPAD-Slim-5/m-p/5361587)
29. [arduino-esp32 #10831: USB-HID không suspend nên remote wakeup thất bại](https://github.com/espressif/arduino-esp32/issues/10831)
30. [ESP-IDF: tinyusb_remote_wakeup + TINYUSB_EVENT_SUSPENDED](https://docs.espressif.com/projects/esp-usb/en/latest/esp32s3/usb_device.html)
31. [Intel: Advanced Wireless Adapter Settings — Wake on Magic Packet cho 7260/7265](https://www.intel.com/content/www/us/en/support/articles/000005585/wireless/legacy-intel-wireless-products.html)
32. [Intel WiFi Adapter Information Guide (PDF) — bảng thuộc tính WoWLAN](https://fcc.report/FCC-ID/bejnt14t90n/4467789.pdf)

---

## 7. "Cắm mạch vào máy tính, bấm là máy bật" — có đúng không?

Có **một nửa** đúng, và chỗ đúng rất quan trọng nên tách bạch ra.

### Cái bạn đang nghĩ tới: chạm 2 chân nút nguồn (PWR_SW)

Nút nguồn trên thùng máy **không phải công tắc điện**. Nó chỉ nối tắt **2 chân
`PWR_SW`** trên mainboard; mainboard thấy chập mạch thì bật nguồn. Nghĩa là:

> Chỉ cần **chập 2 dây đó 0,3–0,5 giây** là máy bật — giống hệt người bấm nút.

Đây đúng là "gửi tín hiệu là được" — tín hiệu chỉ là **một lần chập mạch**. Mạch
ESP32 làm được việc này rất tốt, bằng **relay** hoặc **optocoupler** (cách ly
điện, an toàn hơn). Cách này **không cần WoL, không cần BIOS, không cần mạng**,
chạy được cả khi mainboard đời cũ.

**Nhưng** nó cần: mở nắp thùng máy, tìm header `PWR_SW` (thường góc dưới phải
mainboard), rút dây nút nguồn ra và chia song song, đi dây 2 sợi từ mạch vào
trong máy. Không phải "cắm cáp" mà là **đấu dây vào trong thùng máy**.

### Cắm cáp USB từ mạch vào PC rồi bấm: **không bật được**

Ba lý do vật lý, không cách nào lách bằng phần mềm:

| # | Lý do | Giải thích |
|---|---|---|
| 1 | **PC tắt thì cổng USB mất điện** | Trừ khi BIOS bật "USB standby power" và tắt ErP. Mất điện ⇒ ESP32 **chết luôn**, không ai bấm |
| 2 | **Hai đầu USB không đối xứng** | Cổng USB trên PC là **host**; ESP32-S3 đóng vai **device**. PC tắt = không có host ⇒ không ai nhận tín hiệu. ESP32 **không thể** là host trên board này (native USB GPIO19/20 chỉ chạy device) |
| 3 | **Cáp này để nạp firmware** | Là đường USB-Serial-JTAG để flash và xem log — không phải đường điều khiển nguồn |

Nói ngắn: **USB chỉ nói chuyện được với một cái máy đang chạy.** Nếu máy đang
chạy thì bạn đã khỏi cần bật nó rồi.

### Bốn cách thật, xếp theo công sức

| Cách | Máy đang TẮT hẳn | Máy đang NGỦ (sleep) | Cần làm gì | Đánh giá |
|---|---|---|---|---|
| **A. Wake-on-LAN** (mục 1–4) | ✅ nếu BIOS/NIC cho phép | ✅ chắc chắn | Bật BIOS + Windows, không mở máy | **Nên làm trước** — không đụng phần cứng |
| **B. Chạm `PWR_SW`** | ✅ **luôn luôn**, như bấm tay | ✅ | Mở nắp, đấu 2 dây + relay/optocoupler | Mạnh nhất, chắc nhất; cần độ chế |
| **C. Giả làm bàn phím USB** | ❌ (USB mất điện) | ⚠️ nếu BIOS bật "USB wake S3" | Cắm cáp, Bruce đã có **BadUSB** (dùng `USB.begin()` + HID) | Chỉ dùng cho sleep |
| **D. Mạch tự làm USB host** | ❌ | ❌ | Không khả thi | Bỏ |

### Board của bạn có sẵn gì cho việc này

Đã đọc `firmware/BOARD-SPEC.md`:

- **USB native trên GPIO19/20 — chỉ device**, không có host. Nên cách C làm được
  (Bruce có `src/modules/badusb_ble/badusb_autorun.cpp` dùng `USB.begin()` để
  giả bàn phím), cách D không làm được.
- **Không có header chân mở rộng** trong spec: GPIO đã dùng hết cho màn hình
  (9/10/14/8/18/13), audio (5/6/7/11/12/15/16), 3 nút (0/39/40), LED 48, pin 17,
  sạc 47, power latch 21. Làm cách B sẽ phải **hàn vào chân trống** hoặc dùng
  board phụ.

### Cảnh báo an toàn cho cách B

1. Dùng **relay hoặc optocoupler**, đừng nối thẳng dây của ESP32 vào mainboard.
2. Đấu **song song** với nút nguồn hiện có, đừng cắt bỏ nút.
3. Chập **0,3–0,5 s** rồi nhả. Giữ lâu hơn ~4 s là mainboard hiểu thành **tắt
   nguồn cưỡng bức** — đúng lúc bạn không muốn.
4. Kiểm tra chân `PWR_SW` bằng **đồng hồ vạn năng** trước; đừng đoán theo màu dây.
   Header này thường in nhãn trên mainboard (`PWR_SW`, `PWR_BTN`, `POWER`).
5. Nếu máy đang bật mà bạn chập nhầm vào `RESET_SW` thì máy **khởi động lại**, không
   sao; nhưng chập nhầm `+5VSB` thì hỏng — nên đo trước.

### Chốt lại

- Muốn **không phải mở máy**: làm **A (WoL)**.
- Muốn **chắc chắn 100% bật được kể cả mainboard không hỗ trợ WoL**: làm **B (chạm
  PWR_SW)** — đây chính là "gửi tín hiệu" mà bạn nghĩ tới, chỉ khác là tín hiệu
  đi qua 2 sợi dây vào trong thùng máy, không qua cáp USB.

---

## 8. Laptop: WoL từ xa, và chuyện "cấp nguồn USB dù máy tắt"

### 8.1 Cắm mạch vào laptop có giúp WoL không? — **Không.**

Magic packet phải **tới được card mạng của laptop**. Cắm mạch vào cổng USB chỉ
nối mạch vào **bus USB**, không đưa được frame Ethernet vào card Wi-Fi/LAN của
laptop. Hai đường khác nhau, không thay thế nhau.

> Điều quan trọng: **WoL không cần cắm mạch vào laptop.** Mạch chỉ cần **cùng
> mạng LAN** với laptop và biết MAC của laptop. Cắm ở đâu không quan trọng —
> cắm sạc riêng, để trên bàn, gần router đều được.

### 8.2 "Cấp nguồn cho USB dù máy tắt" — đúng, nhưng **không đủ**

Đây là chỗ dễ hiểu nhầm nhất, cần nói rõ ràng:

| Có được gì | Không có được gì |
|---|---|
| 5V vẫn có trên cổng USB (thường chỉ 1 cổng vàng, có biểu tượng pin/đèn) | **USB host không hoạt động** |
| Mạch ESP32 vẫn **sống** (không bị ngắt điện) | **Không có hệ điều hành** để nhận thiết bị |
| Sạc được điện thoại | **Không có ai "bấm"** gì cả |

Ba thứ đó tách rời. Cổng "Always On USB" chỉ giữ **điện**, không giữ **bộ điều
khiển USB**. Vì vậy bàn phím USB cũng **không** đánh thức được laptop đang tắt
hẳn — và mạch của bạn cũng vậy.

HP nói thẳng điều này trong tài liệu hỗ trợ: *"Most HP laptops cut power to USB
ports when fully shut down... a USB power button cannot turn the system on unless
the laptop supports it at the firmware level (most do not)"* [23](https://h30434.www3.hp.com/t5/Notebook-Hardware-and-Upgrade-Questions/Help-extending-the-power-button/td-p/9591424).

### 8.3 Laptop khác desktop ở ba điểm

| | Desktop | Laptop |
|---|---|---|
| Card mạng | Ethernet onboard, thường **có WoL** | Thường chỉ **Wi-Fi** → cần **Wake on WLAN (WoWLAN)**, ít model có |
| Trạng thái ngủ | S3 hoặc S4 | Phần lớn laptop mới dùng **Modern Standby (S0ix)** — cơ chế wake khác hẳn |
| Nguồn | Luôn cắm điện | **Chạy pin thường không cho wake** — phải cắm sạc |

Ba điểm này giải thích vì sao "WoL trên laptop" hay thất vọng: đa số laptop chỉ
thức được **từ Sleep, khi đang cắm sạc**, và nhiều máy chỉ thức khi cắm **dock
LAN có hỗ trợ wake** [24](https://windowsforum.com/news/how-to-set-up-wake-on-lan-in-windows-11-sleep-shutdown-and-remote-wake.453713/).

### 8.4 Ba đường thật cho laptop, xếp theo độ chắc chắn

| # | Cách | Tắt hẳn (S5) | Sleep (S3/S0ix) | Cần gì | Độ chắc |
|---|---|---|---|---|---|
| **L1** | **Relay/ổ cắm thông minh cắt–cấp sạc** + BIOS *"Power on when AC attached"* | ✅ nếu BIOS có | ✅ | Mạch điều khiển relay; BIOS phải có mục đó | ⭐⭐⭐ cao nhất nếu BIOS hỗ trợ |
| **L2** | **Wake on WLAN/WoL** từ Sleep, cắm sạc | ❌ hiếm khi | ✅ | Card Wi-Fi/LAN hỗ trợ, driver arm được, `powercfg /devicequery wake_armed` có tên card | ⭐⭐ |
| **L3** | **Mạch giả bàn phím USB** (HID) | ❌ không thể | ⚠️ được nếu cổng USB còn điện | `USB.usbAttributes(...REMOTE_WAKEUP)` + `tud_remote_wakeup()` | ⭐ thấp, nhiều bẫy |

#### Về L1 — đây là cách chắc nhất cho laptop

ESP32 đóng/cắt **nguồn sạc** của laptop (qua relay hoặc ổ cắm Wi-Fi), rồi cấp lại.
Nếu BIOS có *"Power on when AC attached"* (ThinkPad hay có: `Config → Power →
Power on with AC attached`), laptop **tự bật** — không cần WoL, không cần mạng
[25](https://toolrom.com/how-to-turn-on-a-lenovo-laptop-without-power-button/).

Thực tế từng hãng:
- **ThinkPad / EliteBook / ProBook**: thường **có** mục này [26](https://h30434.www3.hp.com/t5/Business-Notebooks/EliteBook-wake-power-up-on-Thunderbolt-connection/td-p/8935372).
- **HP 15s / IdeaPad / laptop phổ thông**: **không có** [27](https://h30434.www3.hp.com/t5/Notebook-Boot-and-Lockup/Turn-on-laptop-pc-when-ac-plugged/td-p/9385216) [28](https://forums.lenovo.com/t5/Lenovo-IdeaPad-1xx-3xx-5xx-7xx-Edge-LaVie-Z-Flex-Laptops/Power-ON-when-AC-power-connected-IDEAPAD-Slim-5/m-p/5361587).

Lưu ý: cắt sạc thì laptop **chạy pin**, không tắt — muốn "tắt" phải bảo laptop
shutdown trước (hoặc để nó tự sleep rồi hết pin). Đây là hạn chế thật của L1.

#### Về L3 — bẫy đã biết, đừng mất thời gian

Có một lỗi có thật, đang mở trên repo arduino-esp32: ESP32-S3 với USB-HID
**không chuyển sang trạng thái suspend** khi PC ngủ, nên `tud_remote_wakeup()`
không bao giờ chạy được — dù đã khai `TUSB_DESC_CONFIG_ATT_REMOTE_WAKEUP`
[29](https://github.com/espressif/arduino-esp32/issues/10831). Muốn làm được phải
dùng ESP-IDF `tinyusb_remote_wakeup()` và xử lý đúng sự kiện
`TINYUSB_EVENT_SUSPENDED` [30](https://docs.espressif.com/projects/esp-usb/en/latest/esp32s3/usb_device.html).

### 8.5 Cách tự kiểm trên laptop (làm trước khi tin firmware)

Mở **PowerShell** (quyền Admin):

```powershell
# 1. Laptop đang ngủ kiểu gì?
powercfg /a
#    Có "Standby (S3)"        -> sleep cổ điển, WoL khả thi
#    Có "S0 Low Power Idle"   -> Modern Standby, WoL phụ thuộc hãng + phải cắm sạc

# 2. Card mạng có được phép đánh thức không?  (tên card PHẢI xuất hiện)
powercfg /devicequery wake_armed
powercfg /devicequery wake_programmable

# 3. Xem MAC của card mạng (dùng cho magic packet)
ipconfig /all
```

Nếu `wake_armed` **không** có tên card mạng, thì chưa cách nào qua mạng đánh thức
được máy — sửa driver/BIOS trước, đừng đổ lỗi cho mạch.

Kiểm tra "máy tắt còn điện cho card mạng không": **tắt máy, nhìn đèn cổng LAN**.
Đèn còn sáng = card còn điện = còn hy vọng WoL. Đèn tắt = không bao giờ thức được
qua mạng [24](https://windowsforum.com/news/how-to-set-up-wake-on-lan-in-windows-11-sleep-shutdown-and-remote-wake.453713/).

### 8.6 Kết luận cho trường hợp của bạn

1. **Cắm mạch vào laptop không giúp WoL** — mạch chỉ cần cùng mạng LAN.
2. **Cổng USB còn điện khi tắt máy không giúp bật máy** — thiếu USB host và HĐH.
3. Máy có "Power on when AC attached" → dùng **relay cắt/cấp sạc** là chắc nhất.
4. Máy không có mục đó → **WoL từ Sleep (cắm sạc)**, và chấp nhận "tắt hẳn thì
   không bật được từ xa" — đó là giới hạn phần cứng, không phải giới hạn firmware.
5. Nếu bạn chấp nhận **để laptop Sleep thay vì Shutdown**, mọi thứ dễ hơn rất
   nhiều và WoL gần như chắc chắn chạy.

---

## 9. Trường hợp cụ thể: Dell Inspiron 7467

Máy này **rất thuận lợi cho WoL** — khác với đa số laptop mỏng hiện nay.

| Yếu tố | Inspiron 7467 | Ý nghĩa |
|---|---|---|
| Cổng mạng | **Có RJ-45 Gigabit (10/100/1000)** | WoL cần đúng cái này, không cần dongle |
| Khe Wi-Fi | M.2, Wi-Fi 5 (802.11ac) + BT 4.2 | Có thể có WoWLAN, nhưng LAN chắc hơn |
| Thời điểm | 2017, Kaby Lake, HM175 | BIOS kiểu Dell cổ điển, **có** mục Power Management đầy đủ |
| USB | 1× USB 3.0 **PowerShare**, 2× USB 3.0 | Cổng PowerShare là cổng có điện khi tắt máy |
| Sạc | 90 W, jack DC tròn | Cắt/cấp lại sạc bằng relay là khả thi |

### Bật WoL trên máy này — 3 bước

**Bước 1 — BIOS (F2 lúc khởi động):**

```
F2 → Power Management
     ├── Wake on LAN/WLAN      → LAN Only      (hoặc "LAN or WLAN")
     └── Deep Sleep Control    → Disabled      ← BẮT BUỘC
```
Dell ghi rõ: **Deep Sleep Control = S5/Enabled sẽ tắt hoàn toàn card mạng**, khi đó
WoL không bao giờ chạy. Đây là lỗi số 1 khiến WoL "không hoạt động" trên Dell
[2](https://www.dell.com/support/kbdoc/en-hn/000175283/how-to-setup-wake-on-lan-wol-on-your-dell-system).

Nếu BIOS có `USB PowerShare`: bật nó **chỉ khi** bạn muốn cổng USB còn điện —
nhưng như mục 8.2 đã nói, **nó không giúp bật máy**.

**Bước 2 — Windows (Device Manager):**

```
Network adapters → card LAN (Realtek/Intel) → Properties
  Power Management: ☑ Allow this device to wake the computer
                    ☑ Only allow a magic packet to wake the computer
  Advanced:         Wake on Magic Packet      = Enabled
                    Shutdown Wake-On-LAN      = Enabled   (nếu có, thường Realtek)
                    Energy Efficient Ethernet = Disabled  (nếu có)
```

**Bước 3 — tắt Fast Startup** (nguyên nhân phổ biến nhất của "ngủ thì bật được,
tắt thì không"):

```
Control Panel → Power Options → Choose what the power buttons do
  → Change settings that are currently unavailable
  → BỎ chọn "Turn on fast startup (recommended)"
```

### Kiểm chứng trên máy này

```powershell
powercfg /a            # có "Standby (S3)" nghĩa là sleep cổ điển -> WoL tốt
powercfg /devicequery wake_armed    # tên card LAN phải xuất hiện
ipconfig /all          # ghi lại Physical Address của card Ethernet
```

Phép thử không cần phần mềm: **tắt máy, nhìn đèn cạnh cổng mạng**. Còn sáng =
card còn điện = WoL sẽ chạy. Tắt = Deep Sleep đang bật hoặc BIOS không giữ điện.

### Dùng mạch để đánh thức máy này

```
WiFi → LAN & HTTP → Wake on LAN
   ├── Pick from LAN scan     ← đọc bảng ARP, chọn máy theo MAC
   └── Enter MAC manually     ← gõ tay AA:BB:CC:DD:EE:FF
```

Mạch **không cần cắm vào laptop**. Chỉ cần cùng mạng LAN với laptop (cùng router).
Chọn `Pick from LAN scan` thì danh sách lấy từ **bảng ARP thật** của mạch — tức
những máy mạch đã thấy trong mạng.

### Giới hạn phải biết trước

| Tình huống | WoL có đánh thức được? |
|---|---|
| Laptop đang **Sleep** (S3), cắm sạc | ✅ gần như chắc chắn — Dell hỗ trợ WoL từ S3/S4/S5 |
| Laptop **tắt hẳn** (S5) + Fast Startup đã tắt + Deep Sleep = Disabled | ✅ thường được, chính BIOS Dell giữ điện card |
| Laptop **chạy pin** | ❌ Dell nói rõ: WoL bị tắt khi chạy pin, **phải cắm sạc** |
| Laptop đang **Hibernate** (S4) | ⚠️ tuỳ driver; thử thực tế |
| Mạng dùng **Wi-Fi** thay vì cáp | ⚠️ cần WoWLAN; kém tin cậy hơn nhiều |

Điểm cuối quan trọng: **cắm cáp mạng vào laptop** khi muốn WoL. Máy có cổng
RJ-45 sẵn, đây là lợi thế lớn so với laptop phải dùng dongle USB-C (dongle
thường mất điện khi máy tắt → WoL chết).

---

## 10. Bot Telegram — dùng thật (bản đã build)

### Vì sao đây là mảnh ghép đúng cho bạn

Bạn **chỉ dùng Wi-Fi**. Menu `Wake on LAN` trong mạch chỉ hoạt động khi bạn đang
ở nhà (mạch và laptop cùng mạng). Ra khỏi nhà là hết. Bot Telegram giải quyết
đúng chỗ đó:

```
Điện thoại (bất kỳ đâu, 4G)  →  Telegram  →  mạch GỌI RA api.telegram.org  →  magic packet trong LAN
```

Mạch **gọi ra ngoài**, nên không cần IP công khai, không cần mở cổng, **qua CGNAT
được**. Nhưng phải nói rõ một giới hạn của Wi-Fi (xem 10.5).

### 10.1 Tạo bot (2 phút)

1. Telegram → tìm **@BotFather** → `/newbot` → đặt tên → nhận **token** dạng
   `1234567890:AAH...` (giữ bí mật).
2. Tìm **@userinfobot** → `/start` → nhận **chat id** của bạn (dạng `987654321`).

### 10.2 Cấu hình — làm trên WebUI, không phải bấm nút

Token BotFather dài 46 ký tự. Gõ nó bằng 3 nút trên mạch là cực hình, nên toàn bộ
phần cấu hình nằm trong **WebUI**:

```
WiFi → WebUI control   (mạch báo IP, ví dụ 192.168.4.1)
Mở trình duyệt → tab Dashboard → khung "Wake on LAN"
```

| Ô | Việc |
|---|---|
| **This name is for** + **Refresh** | Liệt kê máy mạch đã thấy trên mạng (ARP). Chọn là MAC tự điền |
| **Name** | Đặt tên cho máy, ví dụ `desktop` |
| **MAC** | Tự điền khi chọn ở trên. Chỉ gõ tay nếu máy không có trong danh sách |
| **Save name** | Lưu tên + MAC vào flash |
| **Wake now** | Gửi packet ngay, mạch báo lại địa chỉ broadcast đã dùng |
| **My machines** | Danh sách đã đặt tên, kèm nút `set default` và `remove` |
| **Bot token** | Dán token BotFather |
| **Your chat id** | Số chat id của bạn |
| **Save bot settings** | Lưu vào flash |
| **Start bot / Stop bot** | Bật/tắt bot không cần vào menu |

### Bạn không cần biết MAC

Đây là điểm chính. Quy trình một lần:

```
1. WiFi → WebUI control → mở IP trên trình duyệt
2. Wake on LAN → Refresh        (mạch tự tìm máy trên mạng của nó)
3. Chọn máy trong ô "This name is for"   → MAC tự điền
4. Gõ tên: desktop  → Save name
5. Bấm "set default" cho máy hay dùng nhất
```

Xong. Từ đó trên Telegram chỉ cần:

```
/wake            ← đánh thức máy mặc định
/wake desktop    ← đánh thức máy tên desktop
/hosts           ← xem danh sách tên đã đặt
```

Tên chỉ dùng **chữ, số, gạch ngang, gạch dưới**, tối đa 20 ký tự. Tên giống MAC
(ví dụ `aabbccddeeff`) bị từ chối — vì lúc đó bạn muốn dán MAC chứ không phải đặt tên.

> **Máy đang ngủ có thể không hiện trong danh sách.** ARP chỉ biết máy nào mạch đã
> nói chuyện. Cách xử lý: bật máy lên một lần (hoặc dùng nó trong ngày), rồi
> Refresh lại. Tên đã lưu thì **không mất** — danh sách nằm trong flash.

Vài điểm cố ý làm như vậy:

- **Token không bao giờ được gửi ngược về trình duyệt.** Ô token chỉ hiện
  `stored (46 chars) - leave blank to keep`. Để trống rồi bấm Save nghĩa là
  "giữ nguyên", không phải "xoá" — vì trình duyệt không có token để gửi lại.
- **Lưu token mới khi bot đang chạy thì bot tự dùng token mới** ở vòng poll kế
  tiếp. Không cần bấm Stop rồi Start.
- **Mở trang không gửi packet nào.** Chỉ nút Send mới gửi, nên vào xem Dashboard
  không làm máy bạn tự bật.
- **Tắt Wi-Fi là bot tự dừng.** Trước đây bot quay vòng "waiting wifi" mãi mà
  không có gì trên màn hình nói nó còn chạy.

Vẫn có đường dự phòng bằng nút bấm khi không có trình duyệt:

```
WiFi → LAN & HTTP → Telegram WoL
   ├── Bot token: not set     ← dán token
   ├── Chat id: not set       ← nhập số chat id
   └── Start bot              ← chạy task nền
```

- Cả hai đường đều **không hiện lại token**, chỉ hiện số ký tự.
- Menu hiện `Telegram WoL [ON]` khi bot đang chạy.

### 10.3 Lệnh bot nghe

| Lệnh | Việc |
|---|---|
| `/wake` | đánh thức máy mặc định |
| `/wake <tên>` | đánh thức máy theo tên, ví dụ `/wake desktop` |
| `/hosts` | danh sách máy đã đặt tên, dấu `>` là máy mặc định |
| `/status` | IP mạch, RSSI, RAM trống, uptime, số máy đã lưu |
| `/help` | danh sách lệnh |

`/wake AA:BB:CC:DD:EE:FF` vẫn chấp nhận nếu bạn đã quen, nhưng **không bắt buộc**:
đặt tên một lần trong WebUI là xong. Lỗi thường gặp:

| Bạn nhắn | Bot trả lời | Vì sao |
|---|---|---|
| `/wake` khi có 3 máy, chưa đặt mặc định | danh sách máy | Bot không đoán bừa |
| `/wake khongtontai` | `No machine named ...` + danh sách | tên chưa lưu |
| `chào bạn` (không có dấu `/`) | im lặng | bot chỉ nghe lệnh bắt đầu bằng `/` |
| người lạ nhắn | `Not authorized. Your chat id: <số>` | không ra lệnh được, chỉ biết id của họ |

### 10.4 Ba hàng rào an toàn đã có trong code

| Hàng rào | Chi tiết |
|---|---|
| **Chỉ chủ bot** | Mọi chat khác bị từ chối. Người lạ nhắn lần đầu sẽ được trả về **chat id của họ**, nhưng **không** điều khiển được gì |
| **Bỏ lệnh tồn** | Khởi động xong là vứt các lệnh Telegram đã xếp hàng — mất điện xong không bị tự bật máy lúc nửa đêm |
| **Không mở cổng** | Mạch chỉ gọi ra; không có server nào chạy trên mạch để người ngoài chọc vào |

Thêm: token và chat id lưu trong `bruce.conf` và **không** bị in ra Serial.

### 10.5 Giới hạn thật của Wi-Fi — đọc kỹ chỗ này

WoL cần card mạng **nghe được magic packet**. Với laptop chỉ nối Wi-Fi:

| Tình huống | Kết quả |
|---|---|
| Laptop **Sleep** hoặc **Modern Standby**, Wi-Fi vẫn bật và card hỗ trợ **WoWLAN** | ⚠️ **có thể** đánh thức — tuỳ card và driver |
| Laptop **tắt hẳn** (S5) | ❌ **không** — card Wi-Fi mất điện hoàn toàn, không ai nghe |
| Laptop Sleep nhưng Windows ngắt Wi-Fi để tiết kiệm pin | ❌ không |
| Inspiron 7467 **cắm cáp LAN** | ✅ WoL chắc chắn (mục 9) |

Nói thẳng: **WoWLAN trên laptop là "có thể", không phải "chắc chắn".** Kể cả khi
mọi thứ đúng, tỉ lệ thành công thấp hơn nhiều so với cắm cáp.

### 10.6 Cách kiểm WoWLAN trên máy bạn trước khi tin bot

```powershell
# 1. Card Wi-Fi có được phép đánh thức không? (tên card Wi-Fi phải xuất hiện)
powercfg /devicequery wake_armed

# 2. Card Wi-Fi có hỗ trợ wake-on-WLAN không?
Get-NetAdapterPowerManagement -Name "Wi-Fi"
#    WakeOnMagicPacket / WakeOnPattern phải có giá trị, không bị "Unsupported"
```

Nếu `wake_armed` **không** có card Wi-Fi → WoWLAN không dùng được, bot chỉ hữu
ích khi laptop nối cáp.

Cách thử thật, 3 bước:
1. Cho laptop **Sleep** (đừng Shutdown), cắm sạc.
2. Từ điện thoại (tắt Wi-Fi, dùng 4G) gửi `/wake <MAC>`.
3. Laptop có lên không? Thử 3 lần rồi tính tỉ lệ.

### 10.7 Nếu WoWLAN thất bại: hai đường thay thế

| Cách | Với trường hợp của bạn |
|---|---|
| **Để laptop Sleep thay vì Shutdown** | Tăng mạnh tỉ lệ thành công, và là cách dễ nhất |
| **Cắm dây LAN** dù chỉ khi đi vắng | Inspiron 7467 có cổng RJ-45 sẵn — đây là cách **chắc nhất**, và dùng được mọi tính năng WoL |
| **Sạc qua ổ cắm relay** (nếu BIOS có Power-on-AC) | Inspiron 7467 dùng BIOS Dell cổ điển — **cần kiểm tra** xem có mục *AC Behavior* không |

### 10.8 Từng bước trên mạch

```
1. Nạp firmware, cấu hình Wi-Fi (WiFi → Connect to WiFi)
2. WiFi → LAN & HTTP → Telegram WoL → Bot token → dán token
3.                                → Chat id  → nhập số
4.                                → Start bot
5. Điện thoại: tắt Wi-Fi, mở Telegram, gửi /wake <MAC>
6. Mạch trả lời "Magic packet sent to ..." 
7. Laptop lên trong 5–30 s (nếu WoWLAN hỗ trợ)
```

Nếu mạch trả lời `Send failed` → mạch chưa vào mạng hoặc không tính được địa chỉ
broadcast: kiểm `/status`.

### 10.9 Chi phí / vận hành

- Mạch phải **bật thường xuyên** (cắm sạc, không tắt nguồn).
- RAM dùng cho TLS: task 10 KB stack; code từ chối chạy nếu còn dưới 80 KB RAM
  trống, để không chết giữa lúc bắt tay TLS.
- Task chạy ưu tiên 1 (thấp hơn UI) nên màn hình không bị đơ.

---

## 11. Card Intel Dual Band Wireless-AC 7265 — tin tốt

Card này **có hỗ trợ Wake on Wireless LAN (WoWLAN)**, và Intel tài liệu hoá đúng
mục cần bật cho dòng 7260/7265: **"Wake on Magic Packet"** trong tab Advanced của
driver, kèm các mục offload riêng cho WoWLAN [31](https://www.intel.com/content/www/us/en/support/articles/000005585/wireless/legacy-intel-wireless-products.html) [32](https://fcc.report/FCC-ID/bejnt14t90n/4467789.pdf).

Nghĩa là: **có đường để đánh thức laptop qua Wi-Fi**, không cần cắm cáp.

### Bật trên Windows (Driver)

```
Device Manager → Network adapters → Intel(R) Dual Band Wireless-AC 7265 → Properties
```

**Tab Advanced** — đây là chỗ quyết định:

| Mục | Đặt thành | Ghi chú |
|---|---|---|
| **Wake on Magic Packet** | **Enabled** | Bắt buộc. Intel ghi mặc định đã Enabled, nhưng phải kiểm |
| **Wake on Pattern Match** | **Disabled** | Bật thì máy tự tỉnh vì traffic lặt vặt (ARP, TCP SYN) — hao pin |
| **ARP offload for WoWLAN** | **Enabled** | Card tự trả lời ARP khi ngủ, để máy ngủ sâu hơn |
| **NS offload for WoWLAN** | **Enabled** | Tương tự cho IPv6 |
| **GTK rekeying for WoWLAN** | **Enabled** | Giữ khoá Wi-Fi khi ngủ; tắt đi thì mất kết nối sau khi AP đổi khoá |
| **Sleep on WoWLAN Disconnect** | **Disabled** | Bật thì mất kết nối là máy ngủ, khó đánh thức |
| **U-APSD support** | **Disabled** (nếu gặp lỗi) | Một số mạng làm WoWLAN không ổn định |

**Tab Power Management** — bắt buộc:

```
☑ Allow the computer to turn off this device to save power   ← phải BẬT
☑ Allow this device to wake the computer
☑ Only allow a magic packet to wake the computer
```

> **Cạm bẫy với card Intel:** nếu **"Allow the computer to turn off this device to
> save power"** bị **TẮT**, thì các ô wake bên dưới bị **mờ đi** và card có thể bị
> cắt điện khi ngủ — WoWLAN không chạy. Phải bật nó thì các ô wake mới dùng được.

### Bật trên MẠNG

WoWLAN cần card **vẫn kết nối AP** khi laptop ngủ:

1. **Chỉ dùng băng 2,4 GHz** cho chắc (7265 hỗ trợ cả 5 GHz, nhưng 2,4 GHz xuyên
   tường tốt hơn — laptop ngủ ở phòng khác vẫn giữ được liên kết).
2. **Tắt "ngắt Wi-Fi khi ngủ"** của Windows: `Power Options → Change plan settings
   → Change advanced power settings → Wireless Adapter Settings → Power Saving
   Mode → On battery/Plugged in: Maximum Performance`.
3. Router: **tắt** các tính năng đá client khi "idle" (một số router gọi là
   *Inactivity timeout*, *Idle disconnect*) — bị đá là mất đường đánh thức.

### Kiểm chứng trên máy này

```powershell
# 1. Card có trong danh sách được phép đánh thức?
powercfg /devicequery wake_armed
#    PHẢI thấy: Intel(R) Dual Band Wireless-AC 7265

# 2. Trình điều khiển có phơi ra tính năng WoWLAN?
Get-NetAdapterAdvancedProperty -Name "Wi-Fi" |
  Where-Object RegistryKeyword -match 'Wake|WoWLAN|Offload' |
  Format-Table DisplayName, DisplayValue, RegistryKeyword

# 3. Sau khi thử đánh thức, xem ai đánh thức
powercfg /lastwake
```

Nếu `wake_armed` **không** có card: driver đang là bản chung của Windows. Cài
**Intel PROSet/Wireless Driver** từ trang hỗ trợ của Dell cho đúng model 7467 —
driver chung của Windows Update thường **không** phơi ra các mục WoWLAN.

### Giới hạn vẫn còn, nói thẳng

| Tình huống | AC 7265 |
|---|---|
| **Sleep (S3)** + cắm sạc + Wi-Fi 2,4 GHz | ⚠️ **khả năng cao** nhưng phải thử thật — đây là điểm mạnh nhất của card này |
| **Modern Standby (S0ix)** | ⚠️ tuỳ máy; Dell 2017 thường dùng S3 nên không gặp |
| **Tắt hẳn (S5)** | ❌ Không. Card Wi-Fi mất điện hoàn toàn |
| **Chạy pin** | ❌ Windows/Dell không giữ wake trên pin |
| **Đã ngắt kết nối Wi-Fi** | ❌ Phải đang kết nối AP |

Máy 2017 như Inspiron 7467 thường **dùng S3 thật** (kiểm bằng `powercfg /a`):
nếu thấy dòng `Standby (S3)` là tin tốt, vì WoWLAN được thiết kế cho đúng trạng
thái đó.

### Quy trình thử, 5 phút

```
1. Cắm sạc laptop
2. Bật đủ 6 mục Advanced + 3 ô Power Management ở trên
3. powercfg /devicequery wake_armed  → phải thấy AC 7265
4. Cho laptop Sleep (Start → Power → Sleep), KHÔNG Shutdown
5. Đợi 1 phút (cho card vào trạng thái ngủ)
6. Điện thoại tắt Wi-Fi, dùng 4G → Telegram → /wake <MAC Wi-Fi>
7. Thử 3 lần, ghi lại kết quả
```

Lấy **MAC của card Wi-Fi** (không phải card LAN):

```powershell
Get-NetAdapter | Where-Object {$_.Name -like "*Wi-Fi*"} | Format-Table Name, MacAddress
```

> Quan trọng: nếu bạn muốn đánh thức qua Wi-Fi thì magic packet phải nhắm **MAC
> của card Wi-Fi (AC 7265)**, không phải MAC card Ethernet. Hai card khác nhau.

### Nếu thử 3 lần không được

Xếp theo khả năng:

1. **Driver chung của Windows** → cài Intel PROSet từ trang Dell.
2. **Windows ngắt Wi-Fi khi ngủ** → đặt Wireless Adapter Power Saving = Maximum
   Performance.
3. **Router đá client idle** → tắt inactivity timeout.
4. **Máy vào Modern Standby thay vì S3** (`powercfg /a` xem) → khó hơn, phụ thuộc firmware.
5. **Vẫn không được** → dùng dây LAN (cổng có sẵn) hoặc để laptop Sleep + relay sạc.
