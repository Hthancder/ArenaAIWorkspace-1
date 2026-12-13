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
