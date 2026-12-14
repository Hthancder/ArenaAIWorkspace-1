# Vì sao bấm "Lưu" trên WebUI làm mạch đơ

Tài liệu này ghi lại **nguyên nhân thật** của lỗi "lưu thông tin máy trên WebUI thì đơ
luôn, không lưu được" và lỗi "bấm Flash OTA là treo", để lần sau không phải dò lại.

Cả hai là **cùng một lỗi gốc**: ghi file cấu hình (`bruce.conf`) ngay bên trong
hàm xử lý của web server.

## Chuyện gì đã xảy ra

Mỗi lần lưu, firmware gọi `BruceConfig::saveFile()`. Hàm này:

1. dựng lại **toàn bộ** file JSON cấu hình,
2. xoá và ghi lại `bruce.conf` trên LittleFS (flash),
3. nếu có thẻ SD thì **copy thêm một lần nữa** sang SD.

Việc đó **không sao** khi nó chạy trên task của menu (task UI). Nhưng nó bị gọi từ
**task HTTP** (AsyncTCP) trong 4 kiểu:

| # | Vấn đề | Hậu quả |
|---|--------|---------|
| 1 | `saveFile()` chạy ngay trong hàm xử lý request | Task HTTP bận ghi flash, trình duyệt chờ chính request đó ⇒ trang quay mãi, "không lưu được" |
| 2 | Một form gọi **nhiều setter**, mỗi setter lại gọi `saveFile()` | Tab Personalize có thể ghi flash **7 lần** cho một lần bấm Lưu |
| 3 | Hai task cùng ghi một file (menu + WebUI) | LittleFS không chống ghi song song ⇒ file cấu hình bị cắt cụt, lần sau đọc lỗi, mạch treo |
| 4 | `isValidWebUISession()` sửa danh sách session trên **mỗi** request | Trong lúc `toJson()` đang duyệt chính danh sách đó để ghi file ⇒ iterator hỏng |

Với OTA, cơ chế là #3 cộng thêm: LittleFS và `Update()` **ghi cùng một chip flash**.
Nếu một lần lưu chen vào giữa lúc đang nhận firmware, lần khởi động sau có thể không
mount được filesystem — đúng kiểu "flash xong thì treo".

## Đã sửa thế nào

**Nguyên tắc: hàm xử lý request chỉ sửa RAM, trả lời trình duyệt, rồi mới xếp hàng lưu.**

- Thêm `webUiRequestConfigSave()`: bật cờ "cần lưu".
- Một task nhỏ riêng (`cfgSave`) nhận cờ, **chờ 150 ms** cho hết các cú bấm dồn dập
  (gộp nhiều lần bấm thành một lần ghi), rồi ghi.
- Task này **không** dựa vào menu, vì WebUI có thể chạy headless (không có menu trên màn).
- Task này **chờ OTA xong** rồi mới ghi (`isOtaInProgress()`), không bao giờ ghi flash
  cùng lúc với firmware.
- `saveFile()` có **mutex**: chỉ một người ghi tại một thời điểm. Nếu chờ quá 2 s thì
  ghi luôn và ghi log, chứ **không bỏ lần lưu** (bỏ là mất thay đổi của người dùng).
- Các setter có bản `...InRam()` (chỉ sửa RAM). Bản gốc vẫn giữ nguyên cho menu.
- `isValidWebUISession()` chỉ **đọc**, không sửa danh sách nữa.
- Danh sách session có **khoá riêng**, và `toJson()` đọc trên **bản sao**.

## Đổi hành vi nhỏ (có chủ ý)

| Trước | Bây giờ |
|-------|---------|
| Đăng nhập ghi flash ngay | Đăng nhập xong là dùng được ngay; flash ghi sau ~150 ms |
| Session cũ bị đẩy xuống cuối mỗi lần dùng (LRU) | Bị loại theo thứ tự đăng nhập cũ trước (tối đa 5 session) |
| `/wifi` trả lại mật khẩu trong câu trả lời | Không trả mật khẩu nữa |

Không mất chức năng nào: mọi bước kiểm tra hợp lệ (`validate...`) của setter cũ vẫn
được gọi, chỉ bỏ đúng phần `saveFile()`.

## Đã kiểm chứng

- `tests/device-ux/consistency-test.py` thêm luật (21)–(26). Mỗi luật đã được
  **mutation-test**: cố tình đưa lỗi cũ trở lại thì test **fail**, sửa lại thì pass.

| Luật | Bắt được gì |
|------|-------------|
| (21) | `saveFile()` / `persistConfig()` nằm trong hàm xử lý request |
| (22) | Route gọi setter Wol có ghi flash (`setWolHosts` thay vì `setWolHostsInRam`) |
| (23) | Có cờ "cần lưu" nhưng **không có** task nào ghi |
| (24) | `isValidWebUISession()` lại sửa vector |
| (25) | Route gọi **bất kỳ** setter nào tự ghi flash (đây là lỗi hay tái phát nhất) |
| (26) | Task lưu không chờ OTA xong |
| (27) | Gọi `SD.begin()` trần (treo mạch khi không có thẻ SD) |
| (28) | Cổng chặn RAM của bot đo `ESP.getFreeHeap()` (đã gồm PSRAM) thay vì RAM nội bộ |
| (29) | `/wol/bot` báo lý do chung chung ("low RAM?") thay vì lý do thật |
| (30) | Parse JSON/`indexOf` trên **nguyên** HTTP response (chưa tách body, chưa giải chunked) |
| (31) | Timeout đọc socket ngắn hơn cửa sổ long-poll |
| (32) | Coi HTTP 304 (long-poll hết hạn, không tin mới) là lỗi poll |
| (33) | Không có cách kiểm tra đường Telegram khi người dùng cần |
| (34) | Chạy kiểm tra TLS ngay trong HTTP handler (chặn cả trang) |
| (35) | Hàm header khai báo public nhưng lại định nghĩa trong anonymous namespace (lỗi biên dịch "ambiguous overload") |
| (36) | Gộp mọi lỗi TLS thành "connect failed" (không phân biệt đồng hồ/DNS/TCP/cert) |
| (37) | Không chạy NTP: mạch không RTC nên sau mất điện mọi cert đều "không hợp lệ" |
| (38) | Nút Test chỉ đọc lại bộ đếm cũ thay vì thực sự gọi Telegram |
| (39) | `httpBody` đòi đúng CRLFCRLF và đúng kích thước chunk, nếu khác thì trả body rỗng |
| (40) | Không đọc được response thì chỉ hiện `HTTP 0, error_code 0` thay vì chính response đó |
| (41) | Vòng đọc response hỏi `connected()` **trước** khi đọc buffer, nên mất toàn bộ response khi server đóng ngay |
| (41b) | Reply rỗng bị báo là "không parse được" thay vì lỗi tầng truyền |
| (41c) | Không kiểm tra kết quả ghi request (ghi nửa chừng vẫn tưởng đã gửi) |

## Bot Telegram không start được ("low RAM?")

**Triệu chứng:** bấm Start bot trên WebUI → `Could not start the bot (low RAM?)`.

**Gốc rễ:** câu "low RAM?" là **phỏng đoán**, không phải kết luận của mạch. Hàm
`wolbot::start()` trả `false` ở **ba** trường hợp khác nhau: thiếu token / thiếu
RAM / `xTaskCreate` thất bại, nhưng handler chỉ in một câu chung. Thêm nữa cổng
chặn RAM đo sai đại lượng:

- `xTaskCreatePinnedToCore` cấp stack từ **RAM nội bộ** (`MALLOC_CAP_INTERNAL`).
  FreeRTOS **không** lấy stack trong PSRAM.
- Cổng cũ so `ESP.getFreeHeap() < 80000`, mà `getFreeHeap()` **đã gồm 8 MB PSRAM**.
  Trên board này con số đó gần như luôn lớn ⇒ cổng cũ **không bao giờ** chặn được
  trường hợp thiếu RAM nội bộ thật, và cũng không giải thích được lỗi.

**Sửa:**

- Đo đúng đại lượng: `heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)`,
  ngưỡng `kMinInternalHeap = 48000` (10 240 B stack + ~38 KB cho TLS).
- `startDetailed()` trả `enum StartResult` (`kStartOk`, `kStartNoCredentials`,
  `kStartLowRam`, `kStartTaskFailed`); `startErrorText()` và `startErrorDetail()`
  biến nó thành câu tiếng người. WebUI **và** menu dùng cùng một nguồn.
- Khi thiếu RAM, thông báo kèm **số liệu**: `(internal RAM free 31 KB, need 46 KB)`.
- `precheck(credentials, internalFree)` là hàm thuần ⇒ test được trên máy tính,
  không cần phần cứng (`tests/telegram-wol`).

**Cách đọc kết quả:** nếu vẫn không start, câu báo lỗi giờ nói rõ:

| Thông báo | Nghĩa | Làm gì |
|---|---|---|
| `Save the bot token and chat id first` | chưa lưu token/chat id | nhập ở tab Dashboard → Telegram |
| `Not enough free internal RAM … (x KB, need 46 KB)` | thiếu RAM nội bộ thật | đóng tab WebUI khác, tắt Screen mirror, rồi Start lại |
| `FreeRTOS refused the bot task (stack exhausted)` | cấp stack thất bại | khởi động lại mạch rồi Start lại |

Số `DMA_FREE` trên Dashboard **chính là** RAM nội bộ còn trống — so trực tiếp với
con số trong thông báo.

## Bot chạy nhưng im lặng, gõ /wake không thấy gì

**Triệu chứng:** WebUI báo bot đang chạy, gửi `/wake` không có phản hồi nào.

**Gốc rễ (hai lỗi cùng lúc, cả hai đều im lặng):**

1. **Không tách body khỏi HTTP response.** `httpsRequest()` trả về **nguyên** thông
   điệp `HTTP/1.1 200 OK\r\n<headers>\r\n\r\n<chunked body>`.
   - `deserializeJson()` nhận chuỗi bắt đầu bằng `HTTP/1.1` ⇒ **luôn** lỗi ⇒ bot
     rơi vào nhánh `bad json` và bỏ qua toàn bộ tin nhắn.
   - Dòng `indexOf("update_id")` dùng để bỏ tồn đọng cũng không bao giờ khớp, vì
     `update_id` nằm **sau** header và **sau** tiền tố kích thước chunk.
2. **Timeout đọc 15 s < long-poll 20 s.** Telegram giữ request mở 20 s; socket
   đóng trước ⇒ mọi vòng poll **không có tin nhắn** (tức gần như tất cả) đều bị
   coi là thất bại.

Kết quả: bot poll liên tục, hiểu **không** một tin nào, và báo trạng thái `ok` —
im lặng theo cả nghĩa "không trả lời" và nghĩa "không báo lỗi".

**Sửa:**

- Thêm `httpBody(raw)`: cắt status line + header, giải framing `chunked`
  (`<hex>\r\n<data>\r\n…0\r\n\r\n`), chịu được chunk khai báo dài hơn dữ liệu.
- `kReadTimeoutSeconds = kPollSeconds + 20` và socket dùng hằng số đó, thay vì
  số 15 viết cứng.
- Bot **chào khi khởi động** (`Bruce WoL bot online`) để phân biệt "không chạy"
  với "chạy mà không nghe thấy gì".
- Đọc `ok:false` từ Telegram: `bad token` / `webhook set` / `rejected <code>`,
  thay vì báo `ok` khi token sai.

Luat test (30), (30b), (31), (31b) + mutation-test.

## Bot vẫn im sau khi đã sửa parse: tự chẩn đoán thay vì đoán

Đã sửa hai lỗi trên mà bot vẫn không trả lời thì **không được đoán tiếp**. Bản này
thêm bốn thứ để mạch tự nói ra nó hỏng ở đâu:

**1. Nút "Test connection" trong tab Dashboard (WoL).** Gọi một lần `getMe` trên
task riêng rồi báo:

| Kết quả | Nghĩa | Làm gì |
|---|---|---|
| `OK: Telegram reachable, bot @ten_bot` | TLS + token đều đúng | bot phải trả lời; nếu không, gõ `/status` |
| `REJECTED: {...}` | mạng tốt, **token sai** | dán lại token từ BotFather |
| `FAILED: connect failed (tls/network, N so far)` | không kết nối được | Wi-Fi/DNS, hoặc đồng hồ mạch sai |
| `FAILED: could not start the test task` | thiếu RAM nội bộ | đóng tab khác rồi thử lại |

**2. HTTP 304 không còn bị coi là lỗi.** `getUpdates` trả **304** khi long-poll
hết hạn mà không có tin mới — tức gần như mọi lần. Code cũ coi body rỗng là
"poll error", nên một đường truyền tốt vẫn hiện là hỏng.

**3. `/status` trên Telegram in đủ số liệu:** `Polls / idle / failed / connect
fail / Last HTTP / Last error / State`. Đây là thứ phân biệt "chưa bao giờ tới
được Telegram" với "tới được nhưng bị từ chối" với "tới được, hiểu đúng, mà mạch
không gửi được".

## "connect failed" — mạch không mở được HTTPS tới Telegram

**Triệu chứng:** Test connection báo `FAILED: connect failed (tls/network, N so far)`.

Câu đó gộp **bốn** lỗi khác nhau, mỗi lỗi một cách sửa. Bản này phân tầng:

| Thông báo mới | Nghĩa | Cách sửa |
|---|---|---|
| `clock wrong (1970-01-01): TLS cannot verify any certificate` | đồng hồ mạch sai | tự sửa: bản này chạy NTP trước mỗi lần kết nối |
| `DNS failed for api.telegram.org (no internet, or a bad DNS server)` | không phân giải được tên | kiểm tra Wi-Fi/mạng |
| `TCP 443 unreachable at <ip> (check firewall/route)` | DNS chạy nhưng TCP 443 không tới được máy chủ | kiểm tra tường lửa/route hoặc thử mạng khác |
| `TLS handshake failed; internal X KB (largest Y), PSRAM Z KB; check clock/cert` | TCP tới được Telegram nhưng TLS thất bại hoặc không đủ heap liên tục | kiểm tra giờ; nếu đúng, xem internal-largest và PSRAM trong log |

`HTTPC_ERROR_CONNECTION_REFUSED` không chứng minh máy chủ Telegram chủ động từ chối:
`WiFiClientSecure` cũng dùng lỗi này khi DNS, TCP hoặc TLS handshake thất bại. Bản
mới chạy chẩn đoán DNS/TCP trước khi kết luận; nếu nhận thông báo TCP unreachable, thử
hotspot/mạng khác. Nếu hotspot chạy được, router/ISP/DNS của mạng cũ đang chặn hoặc
không định tuyến được tới `api.telegram.org:443`.

### Đối chiếu ESP-Claw và phần áp dụng ở đây

ESP-Claw của Espressif cũng nhận/gửi Telegram qua HTTPS long-poll. Phần đáng học cho
lỗi này không phải agent/LLM, mà là cách dùng tài nguyên ESP32: Telegram transport
dùng `esp_http_client` với buffer 2 KB, CRT bundle, timeout lớn hơn poll; cấu hình
bật `CONFIG_MBEDTLS_EXTERNAL_MEM_ALLOC`, và tạo task stack theo hướng ưu tiên PSRAM.
Board này có 8 MB OPI PSRAM nhưng trước đó bot và tác vụ test dành stack TLS từ SRAM
nội bộ; kết quả còn khoảng 38 KB cho handshake. Bản sửa áp dụng các phần phù hợp:
mbedTLS có thể cấp phát ngoài, Wi-Fi/LWIP có thể thử PSRAM, stack bot/test chuyển sang
PSRAM, và lỗi TLS báo cả internal-largest lẫn PSRAM free. Vẫn giữ Telegram Bot API
hiện có; không cần cài cả framework ESP-Claw.

**Gốc rễ của trường hợp hay gặp nhất:** board **không có chip RTC**, và **toàn bộ
repo không chạy NTP** (chỉ `wg.cpp`, mà module đó bị loại khỏi board này). Sau mỗi
lần mất điện, đồng hồ về năm 2026-05-20 hoặc 1970, nên **mọi** chứng chỉ đều nằm
ngoài hạn sử dụng → TLS từ chối → WebUI chỉ nói "connect failed".

Vì vậy `httpsRequest()` giờ gọi `syncClock()` trước: nếu năm không nằm trong
2024..2037 thì chạy SNTP (`pool.ntp.org`, `time.google.com`, `time.cloudflare.com`),
chờ tối đa 8 giây, rồi lưu giờ vào NVS để lần khởi động sau đúng ngay.

## "REJECTED: Telegram refused the token (HTTP 0, error_code 0)"

**Triệu chứng:** Test connection báo hai số **bằng 0**. Cả hai chỉ nhận giá trị 0 khi
phép parse **không khớp gì**, nên đây là thông báo vô nghĩa — nó không phải "token
sai", nó là "không đọc được câu trả lời".

TLS đã ổn (đó là tiến bộ: NTP + chẩn đoán phân tầng đã sửa tầng dưới). Lỗi nằm ở
`httpBody`:

1. **Đòi đúng `\r\n\r\n`.** Nếu response dùng `\n` thuần (proxy/gateway viết lại,
   hoặc framing lạ), hàm trả **body rỗng** ⇒ parse thất bại ⇒ hai số 0.
2. **Đọc sai kích thước chunk**, để sót đuôi `\r\n0\r\n\r\n` dính vào JSON ⇒
   parser từ chối cả body.

**Sửa:** nhận cả hai kiểu xuống dòng; không có header terminator mà thấy `{` thì coi
như body; cắt đuôi chunk `\r\n0\r\n` ở cuối. Test `tests/telegram-wol` có 9 ca,
gồm LF-only, thiếu terminator, và chunk khai báo sai kích thước.

**Và để lần sau không phải đoán:** nếu vẫn không parse được, thông báo giờ kèm
**chính response thô** (đã lọc token, thay `\r\n` bằng `|`/`~`, tối đa 110 ký tự),
cả trên UI lẫn trong `/status`:

```
Telegram answered but the reply could not be parsed. Raw: HTTP/1.1 401 ...|...
```

Token được thay bằng `/bot<TOKEN>` trước khi lưu, vì `/status` đọc được từ chat.

## `Raw:` trống rỗng — lỗi gốc nằm ở vòng đọc socket

**Triệu chứng:** `FAILED: Telegram answered but the reply could not be parsed. Raw:`
với phần Raw **trống hoàn toàn**. Nếu thật sự parse lỗi thì Raw phải có nội dung; trống
nghĩa là **không có gì được đọc về**.

**Gốc rễ:**

```cpp
while (client.connected() && millis() < deadline) {   // ← hỏi trước
    while (client.available()) { ... }                 // ← rồi mới đọc
```

Telegram trả lời rồi **đóng kết nối ngay** (`Connection: close`). Tại thời điểm kiểm
tra, `connected()` đã `false` trong khi **toàn bộ response vẫn nằm trong buffer chưa
đọc**. Vòng lặp thoát ngay ⇒ `raw` rỗng ⇒ `httpBody` rỗng ⇒ `HTTP 0, error_code 0`
⇒ và khi thêm chẩn đoán thì ra `Raw:` trống.

Đây là lý do **bốn bản sửa liên tiếp** (chunked, timeout, 304, framing) đều không
giải quyết được: chúng đều sửa **parser**, trong khi lỗi nằm ở **vòng đọc**.

**Sửa:** đọc hết buffer **trước**, chỉ thoát khi đã cạn *và* kết nối đóng:

```cpp
while (millis() < deadline) {
    while (client.available()) { ... }                        // đọc trước
    if (!client.connected() && client.available() == 0) break; // cạn + đóng
    vTaskDelay(...);
}
```

Thêm hai chẩn đoán để lỗi này không bao giờ im lặng lại:

- `send failed: wrote N of M bytes (socket closed mid-request)` — kiểm tra số byte
  ghi thật, vì ghi nửa chừng cũng cho ra reply rỗng.
- `server returned nothing (request sent, connection closed silently)` — reply rỗng
  được báo là lỗi **tầng truyền**, không phải "không parse được".

**4. Lời chào lúc khởi động giờ có báo lỗi.** Nếu gửi tin "bot online" thất bại,
trạng thái thành `greeting failed` ngay trên WebUI — thay vì im lặng tuyệt đối.

- Toàn bộ 18 bộ test: **OK**.
- Patch `firmware/dsolution-183-2mic-bruce.patch` apply sạch lên upstream `main`.
- Build thật trên CI: **xanh**.

## Nếu còn đơ

Đừng đoán. Trước khi sửa, xác định **ai đang giữ task HTTP**. Ba câu hỏi theo thứ tự:

1. Việc đó có ghi flash / đọc SD không? (nếu có ⇒ phải đưa ra khỏi handler)
2. Nó có chờ một task khác đang chờ chính nó không? (deadlock)
3. Nó có giữ khoá nào trong khi gọi `display...` / `delay()` / `Serial.print` không?

Ghi lại request nào treo (mở DevTools → Network, xem request nào không trả về), rồi
tra đúng hàm xử lý của route đó.
