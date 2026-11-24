# Báo người thân qua bot: API, chat_id, giới hạn

Tài liệu kỹ thuật cho tính năng **Báo người thân** (SPEC mục 20, 21). Mọi thông tin dưới đây phải khớp tài liệu chính thức của nền tảng; mục nào chưa xác minh được được ghi rõ.

## Nguyên tắc chung

- **Không có máy chủ riêng.** App iPhone gọi thẳng API của bot. Không có server trung gian, không có tài khoản người dùng, không có cơ sở dữ liệu đám mây.
- **Dữ liệu đi qua máy chủ của nền tảng.** Tin nhắn và vị trí gửi qua máy chủ **Telegram** (đặt ở nước ngoài). Nếu dùng Zalo, dữ liệu đi qua máy chủ **Zalo** (Việt Nam). Người dùng phải đồng ý trước khi bật tính năng.
- **Token bot là bí mật.** Token lưu trong Keychain của iPhone, không vào UserDefaults, log, Lịch sử hay bản sao lưu không mã hoá. Token chỉ được gửi tới API của chính nền tảng đó.
- Người dùng tự tạo bot của mình và miễn phí. Không có tài khoản trả phí.

## 1. Telegram Bot API

### 1.1. Địa chỉ API

```
https://api.telegram.org/bot<TOKEN>/<TEN_PHUONG_THUC>
```

- Gọi bằng HTTPS, phương thức `POST` (hoặc `GET`) với tham số dạng JSON hoặc form.
- Các phương thức app dùng:

| Phương thức | Dùng để | Tham số chính |
|---|---|---|
| `getMe` | Kiểm token, lấy tên bot | — |
| `getUpdates` | Đọc tin mới gửi tới bot, lấy `chat_id` và tên người nhắn | `offset`, `timeout`, `allowed_updates` |
| `sendMessage` | Gửi tin chữ | `chat_id`, `text` |
| `sendLocation` | Gửi ghim vị trí | `chat_id`, `latitude`, `longitude` |
| `deleteWebhook` | Gỡ webhook nếu có, để `getUpdates` hoạt động | — |

Nguồn chính thức: <https://core.telegram.org/bots/api>

### 1.2. Cách lấy `chat_id`

Telegram không cho bot nhắn trước cho người chưa từng nhắn với bot. Người thân phải mở bot và bấm **Start** (hoặc nhắn một tin bất kỳ) trước.

1. Người thân mở link bot (`https://t.me/<ten_bot>`) và bấm **Start**, hoặc nhắn mã nối do app đưa ra.
2. App gọi `getUpdates`. Trong phản hồi, lấy `result[i].message.chat.id` và `result[i].message.from.first_name`.
3. Đối với **nhóm** Telegram: `chat_id` là số âm. Bot phải được thêm vào nhóm. Với bot ở chế độ privacy mặc định, bot chỉ thấy lệnh (dạng `/lệnh`) hoặc tin trả lời trực tiếp bot.
4. Tin cũ: Telegram giữ tin chưa được xác nhận (chưa gọi `getUpdates` với `offset` lớn hơn) trong khoảng **24 giờ**.

Lưu ý:
- `getUpdates` **không dùng được khi bot đang có webhook**: Telegram trả lỗi `409 Conflict`. Nếu gặp lỗi này, gọi `deleteWebhook` trước. App chỉ dùng long polling (`getUpdates`), không đặt webhook.
- Chỉ gọi `getUpdates` từ một nơi tại một thời điểm. Hai client cùng gọi sẽ giành tin của nhau.

Nguồn: <https://core.telegram.org/bots/api#getupdates>, <https://core.telegram.org/bots/api#chat>

### 1.3. Giới hạn tin

| Mục | Giới hạn | Ghi chú |
|---|---|---|
| Độ dài `text` của `sendMessage` | **4096 ký tự** (sau khi xử lý thực thể) | App cắt gọn trước khi gửi; gửi văn bản thuần, không MarkdownV2/HTML |
| Độ dài `caption` ảnh | 1024 ký tự | App không dùng ảnh |
| Tốc độ gửi chung | khoảng **30 tin/giây** | Theo FAQ Telegram, cần kiểm lại khi nâng cấp |
| Tốc độ một cuộc chat | khoảng **1 tin/giây** | Theo FAQ Telegram |
| Tốc độ trong nhóm | khoảng **20 tin/phút** | Theo FAQ Telegram |

Khi bị giới hạn, Telegram trả `429 Too Many Requests` kèm `retry_after`. App phải chờ đúng số giây đó.

Nguồn: <https://core.telegram.org/bots/api#sendmessage>, <https://core.telegram.org/bots/faq#my-bot-is-hitting-limits-how-do-i-avoid-this>

### 1.4. Người thân chặn bot

- Nếu người thân chặn bot, `sendMessage` trả `403 Forbidden` (bot was blocked by the user). App báo "Không gửi được" và không gửi lại vô hạn.
- Người thân ngừng nhận bằng cách chặn bot hoặc nhắn `/stop`. Cần đảm bảo bot xử lý lệnh này.

---

## 2. Zalo Bot Platform

### 2.1. Trạng thái xác minh

**Chưa xác minh được.** Trong phiên làm việc tạo tài liệu này, không truy cập được tài liệu chính thức của Zalo Bot Platform (trang `bot.zapps.me` và tài liệu API). Vì vậy tài liệu này **không ghi** địa chỉ API, cách lấy `chat_id`, hay giới hạn tin của Zalo. Ghi đoán sẽ sai, nên không ghi.

Nguồn cần kiểm: trang Zalo Bot Platform hiện hành (`https://bot.zapps.me`; kiểm lại đường dẫn tài liệu API khi làm).

### 2.2. Kết luận: có đọc được tin không cần webhook không?

**Chưa xác nhận.** Theo quy định của SPEC mục 21: nếu Zalo Bot Platform không có cách đọc tin mới không cần webhook, đợt này **bỏ phần Zalo**, chỉ làm Telegram, và không dựng máy chủ để thay.

Quyết định đợt này: **bỏ Zalo khỏi đợt này, chỉ làm Telegram.** Phần Zalo sẽ được đưa lại khi đã xác minh trên tài liệu chính thức rằng bot đọc được tin bằng cách kéo (không dùng webhook).

Điều kiện để đưa Zalo lại:
1. Tài liệu chính thức có phương thức đọc tin mới kiểu `getUpdates` hoặc tương đương, không cần đặt webhook.
2. Ghi vào mục này: địa chỉ API, cách lấy người nhận, giới hạn độ dài tin, kèm link nguồn.

---

## 3. Tóm tắt cho người làm

| Nền tảng | Trạng thái đợt này | Địa chỉ API | Giới hạn chính |
|---|---|---|---|
| Telegram | Làm | `https://api.telegram.org/bot<TOKEN>/` | 4096 ký tự/tin; 429 khi quá tốc độ |
| Zalo | **Bỏ khỏi đợt này** (chưa xác minh đọc tin không webhook) | Chưa xác minh | Chưa xác minh |

Không có máy chủ riêng ở cả hai trường hợp. Dữ liệu đi qua máy chủ Telegram (nước ngoài).

## 4. Tham chiếu lỗi thường gặp

| Mã | Ý nghĩa | App làm gì |
|---|---|---|
| 401 | Token sai hoặc đã thu hồi | Báo "token sai", yêu cầu dán lại |
| 403 | Người thân chặn bot | Báo "không gửi được", không thử lại vô hạn |
| 409 | Đang có webhook khi gọi `getUpdates` | Gọi `deleteWebhook`, thử lại |
| 429 | Quá tốc độ | Chờ `retry_after` rồi thử lại |
