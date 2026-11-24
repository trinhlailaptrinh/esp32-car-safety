# Báo người thân qua bot: API, chat_id, giới hạn

Tài liệu kỹ thuật cho tính năng **Báo người thân** (SPEC mục 20, 21). Mọi thông tin dưới đây phải khớp tài liệu chính thức của nền tảng. Số liệu đã đối chiếu với tài liệu chính thức ngày 24/11/2026; link nguồn ghi ngay sau mỗi mục.

## Nguyên tắc chung

- **Không có máy chủ riêng.** App iPhone gọi thẳng API của bot. Không có server trung gian, không có tài khoản người dùng, không có cơ sở dữ liệu đám mây.
- **Dữ liệu đi qua máy chủ của nền tảng.** Tin nhắn và vị trí gửi qua máy chủ **Telegram** (đặt ở nước ngoài). Dữ liệu Zalo đi qua máy chủ **Zalo**. Người dùng phải đồng ý trước khi bật tính năng.
- **Token bot là bí mật.** Token lưu trong Keychain của iPhone, không vào UserDefaults, log, Lịch sử hay bản sao lưu không mã hoá. Token chỉ được gửi tới API của chính nền tảng đó.
- Người dùng tự tạo bot của mình và miễn phí. Không có tài khoản trả phí.

## 1. Telegram Bot API

### 1.1. Địa chỉ API

```
https://api.telegram.org/bot<TOKEN>/<TEN_PHUONG_THUC>
```

- Gọi bằng HTTPS, phương thức `GET` hoặc `POST`, nhận `application/json`.
- Các phương thức app dùng:

| Phương thức | Dùng để | Tham số chính |
|---|---|---|
| `getMe` | Kiểm token, lấy tên bot | không có tham số |
| `getUpdates` | Đọc tin mới gửi tới bot, lấy `chat_id` và tên người nhắn | `offset`, `limit` (1–100, mặc định 100), `timeout` (mặc định 0 = short polling), `allowed_updates` |
| `sendMessage` | Gửi tin chữ | `chat_id`, `text` (1–4096 ký tự sau khi phân tích entities), `parse_mode` (bỏ trống = văn bản thuần) |
| `sendLocation` | Gửi ghim vị trí | `chat_id`, `latitude`, `longitude` (Float, bắt buộc) |
| `deleteWebhook` | Gỡ webhook nếu có, để `getUpdates` hoạt động | — |

Nguồn chính thức (đã đối chiếu 24/11/2026): <https://core.telegram.org/bots/api>, <https://core.telegram.org/bots/features>, <https://core.telegram.org/bots/faq>

### 1.2. Cách lấy `chat_id`

Telegram không cho bot nhắn trước cho người chưa từng nhắn với bot. Người thân phải mở bot và bấm **Start** (hoặc nhắn một tin bất kỳ) trước.

1. Người thân mở link bot và bấm **Start**, hoặc nhắn mã nối do app đưa ra. Deep link `https://t.me/<bot>?start=<tham số>` cho phép gửi kèm mã nối; tham số chỉ gồm A–Z, a–z, 0–9, `_`, `-`, tối đa 64 ký tự. Bot nhận tin dạng `/start <tham số>`.
2. App gọi `getUpdates`. Trong phản hồi, lấy `result[i].message.chat.id` và `result[i].message.from.first_name`.
3. Đối với **nhóm** Telegram: `chat_id` là số âm. Bot phải được thêm vào nhóm. Với bot ở chế độ privacy mặc định, bot chỉ thấy lệnh (dạng `/lệnh`) hoặc tin trả lời trực tiếp bot.
4. Update được xác nhận khi gọi lại với `offset` lớn hơn `update_id`. Server giữ update tối đa **24 giờ**.

Lưu ý:
- `getUpdates` **không chạy khi đã đặt webhook**. Nếu gặp lỗi `409 Conflict`, gọi `deleteWebhook` trước. App chỉ dùng `getUpdates`, không đặt webhook.
- Chỉ gọi `getUpdates` từ một nơi tại một thời điểm. Hai client cùng gọi sẽ giành update của nhau.

Nguồn: <https://core.telegram.org/bots/api#getupdates>, <https://core.telegram.org/bots/api#chat>

### 1.3. Giới hạn tin

| Mục | Giới hạn | Ghi chú |
|---|---|---|
| Độ dài `text` của `sendMessage` | **1–4096 ký tự** (sau khi phân tích entities) | App cắt gọn trước khi gửi; để `parse_mode` trống (văn bản thuần) |
| Tốc độ một cuộc chat | không quá khoảng **1 tin/giây** | Vượt thì lỗi **429** |
| Tốc độ trong nhóm | tối đa **20 tin/phút** | |

Khi bị giới hạn, Telegram trả lỗi 429. App chờ rồi thử lại, không gửi dồn.

Nguồn: <https://core.telegram.org/bots/api#sendmessage>, <https://core.telegram.org/bots/faq>

### 1.4. Người thân chặn bot

- Người thân chặn bot: bot nhận update `my_chat_member`. Khi gửi bị từ chối, app xử lý mọi lỗi 4xx là **"không gửi được"** và không gửi lại vô hạn.
- Người thân ngừng nhận bằng cách chặn bot hoặc nhắn `/stop`. Bot cần xử lý lệnh `/stop`.

---

## 2. Zalo Bot Platform

### 2.1. Địa chỉ API

```
https://bot-api.zaloplatforms.com/bot<BOT_TOKEN>/<method>
```

- Tên phương thức phân biệt hoa thường. Gọi bằng `POST`, body JSON UTF-8.
- Phản hồi có dạng `{ok, result, description, error_code}`.
- Không dùng `bot-api.zapps.me`.

Nguồn chính thức (đã đối chiếu 24/11/2026): <https://bot.zapps.me/docs>, cùng nội dung tại <https://bot.zaloplatforms.com/docs>; trang gọi API <https://bot.zapps.me/docs/call-api>, xác thực <https://bot.zapps.me/docs/authorize>.

### 2.2. Đọc tin không cần webhook: có

**Zalo đọc được tin không cần webhook.** Phương thức `getUpdates` (<https://bot.zapps.me/docs/apis/getUpdates>) cho phép app kéo tin mới. Vì vậy **giữ Zalo trong đợt này**.

Khác biệt với Telegram:
- `getUpdates` chỉ có tham số `timeout` (mặc định 30 giây). Không có `offset`.
- `getUpdates` không dùng được khi đã đặt webhook. Gọi `deleteWebhook` trước.
- `result` là **một** sự kiện (`event_name`, `message`), không phải mảng. App gọi lặp lại khi đang ở màn nối người thân và xử lý từng sự kiện.
- HTTP `408` nghĩa là hết giờ mà không có sự kiện nào. Không phải lỗi.

### 2.3. Cách lấy `chat_id`

- `chat_id` là `message.chat.id` trong sự kiện. Chỉ nhận chat riêng (`chat_type` là `PRIVATE`).
- Người thân mở bot trên Zalo và **tự gõ mã nối**. Zalo không có deep link kèm tham số, nên app không tự điền được mã.
- Bot chỉ gửi được cho người đã nhắn với bot. Tài liệu không nói khung thời gian trả lời.

Nguồn: <https://bot.zapps.me/docs/apis/getUpdates>

### 2.4. Tạo bot Zalo

1. Trong Zalo, tìm OA **"Zalo Bot Manager"**.
2. Chọn **Tạo bot** → **Zalo Bot Creator**. Tên bot bắt đầu bằng "Bot".
3. Zalo gửi **token** về qua tin nhắn. Token có dạng `12345689:abc-xyz`, **không hết hạn**.
4. Đổi token: vào **Zalo Bot Creator** → **Thiết lập**. Token mới được gửi qua Zalo.

Nguồn: <https://bot.zapps.me/docs/create-bot>

### 2.5. Giới hạn tin

| Mục | Giới hạn | Ghi chú |
|---|---|---|
| Độ dài `text` của `sendMessage` | **1–2000 ký tự** | Có `parse_mode` tuỳ chọn |
| Gửi vị trí | **Không có** `sendLocation` | App chỉ gửi link bản đồ trong chữ |
| Nhóm | Đang thử nghiệm nội bộ (beta) | Đợt này **chỉ chat riêng** |
| Hạn mức tin hằng tháng | **Chưa xác minh** | Mỗi `sendMessage` tính vào hạn mức. Vượt thì lỗi **429**; app hiện lỗi rõ ràng |
| Giá | **Chưa xác minh** | |

Nguồn: <https://bot.zapps.me/docs/apis/sendMessage>

### 2.6. Xác minh token

`getMe` trả `id`, `account_name`, `account_type`, `can_join_groups`. App dùng để kiểm token và hiện tên bot.

Nguồn: <https://bot.zapps.me/docs/apis/getMe>

---

## 3. Tóm tắt cho người làm

| Nền tảng | Trạng thái đợt này | Địa chỉ API | Giới hạn chính |
|---|---|---|---|
| Telegram | Làm | `https://api.telegram.org/bot<token>/<method>` | Văn bản 1–4096 ký tự; khoảng 1 tin/giây mỗi chat; nhóm 20 tin/phút |
| Zalo | Làm (chỉ chat riêng) | `https://bot-api.zaloplatforms.com/bot<BOT_TOKEN>/<method>` | Văn bản 1–2000 ký tự; không có vị trí; hạn mức tháng chưa xác minh |

Không có máy chủ riêng ở cả hai nền tảng. Dữ liệu đi qua máy chủ Telegram (ở nước ngoài) hoặc máy chủ Zalo.

## 4. Tham chiếu lỗi thường gặp

| Mã | Nền tảng | Ý nghĩa | App làm gì |
|---|---|---|---|
| 401 | Telegram | Token sai hoặc đã thu hồi | Báo "token sai", yêu cầu dán lại |
| 4xx khác khi gửi | Telegram | Người thân chặn bot hoặc không gửi được | Báo "không gửi được", không thử lại vô hạn |
| 409 | Telegram | Đang có webhook khi gọi `getUpdates` | Gọi `deleteWebhook`, thử lại |
| 429 | Telegram | Quá tốc độ | Chờ rồi thử lại |
| 408 | Zalo | Hết giờ không có sự kiện | Không phải lỗi; gọi lại `getUpdates` |
| 422 | Zalo | Bot không được phép gửi tới `chat_id` này | Báo "không gửi được" cho người dùng |
| 429 | Zalo | Vượt hạn mức tin hằng tháng | Báo lỗi rõ ràng |
