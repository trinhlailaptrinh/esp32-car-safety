# Xe An Toàn

## Vấn đề

Dự án STEM của học sinh: một bộ ESP32 giá rẻ gồm cảm biến khí MQ9, radar HLK-LD2420 24 GHz, còi, ba đèn LED và một nút nhấn, lắp trên xe hoặc trong nhà, giải quyết hai nguy cơ chết người:

1. **Người bị bỏ quên trong xe**, nhất là trẻ em, học sinh ngủ quên trên xe đưa đón khi người lớn đã khoá xe đi.
2. **Khí độc**: CO từ khí thải, bếp than, máy phát điện; gas LPG hoặc metan rò rỉ trong xe hay trong nhà.

Bản hiện tại có firmware chạy được và một app iPhone nối qua WiFi của ESP32. Điểm yếu lớn nhất: app chỉ làm việc khi đang mở trên màn hình và iPhone nối WiFi của ESP32, nên đúng lúc nguy hiểm nhất (tài xế khoá xe, bỏ điện thoại vào túi, đi xa) thì app không làm được gì. Giao diện cũng chỉ là một danh sách cơ bản.

Bản này viết lại cả hai đầu: firmware rõ ràng, có test, nói chuyện với iPhone qua **Bluetooth Low Energy**; app chuyên nghiệp, chạy nền, biến chính việc mất Bluetooth thành tín hiệu "người lái vừa rời xe".

## Người dùng mục tiêu

- Học sinh và giáo viên trình bày dự án STEM: cần demo chắc chắn trước ban giám khảo, kể cả khi mạch trục trặc, và giải thích được nguyên lý.
- Phụ huynh, tài xế xe đưa đón học sinh: cần nhắc đúng lúc, báo động rõ, thao tác một tay.
- Gia đình đặt thiết bị trong nhà: cần biết có khí độc khi đang ở nhà.

## Phần cứng

Giữ nguyên linh kiện và sơ đồ chân trong `README.md`, `CarSafety/config.h`: ESP32 DevKit V1, MQ9 qua cầu chia áp ở GPIO34, LD2420 ở GPIO16/17/27, còi GPIO25, LED GPIO26/14/33, nút GPIO32. Không thêm linh kiện bắt buộc. Thêm một chức năng không cần linh kiện mới: LED xanh dương có sẵn trên board (GPIO2) sáng khi đang nối iPhone.

## MVP

### Firmware ESP32

1. **Lõi logic thuần, có test**: toàn bộ quyết định (mức khí có ngưỡng, xác nhận, trễ; chế độ đỗ xe; đếm thấy người; mức báo động; tắt tiếng; tự đỗ xe; nơi lắp) nằm trong tệp C++ không phụ thuộc Arduino, nhận đầu vào gồm số đo và thời gian, chạy test trên máy Mac. Giữ nguyên hành vi đã mô tả ở README: CO 50/200 ppm, khí cháy 1000/5000 ppm, xác nhận 3 giây, hạ mức sau 5 giây, trễ 20%, chờ 30 giây sau khi đỗ, thấy người 5 giây thì báo, mất dấu thì đếm giảm một nửa tốc độ.
2. **Bộ đọc radar và MQ9 tách phần tính toán**: phân tích dữ liệu LD2420 (chế độ văn bản và khung nhị phân) và công thức Rs, ppm, trung vị là hàm thuần có test.
3. **Bluetooth theo `docs/GIAO_THUC_BLE.md`**: quảng bá, ghép đôi có mã, khung trạng thái, lệnh, nhật ký 16 sự kiện gần nhất; LED GPIO2 báo kết nối. Mã ghép đôi đặt trong `config.h`, mặc định `246810`.
4. **Tự đỗ xe khi mất Bluetooth** (mặc định bật, chỉ khi nơi lắp là xe): đã từng nối iPhone trong lần bật nguồn này, mất kết nối liên tục 60 giây thì vào chế độ đỗ xe (rồi vẫn chờ 30 giây như thường). Nối lại mà chưa báo động thì tự thoát nếu chế độ đỗ này do tự động. Có báo "người" thì chỉ tắt bằng xác nhận.
5. **Nơi lắp xe hoặc nhà**, lưu qua mất điện. Trong nhà: không có chế độ đỗ xe và không có báo "bỏ quên"; radar chỉ là "có người trong phòng"; khí ở mức cảnh báo trở lên kèm có người thì báo CRITICAL.
6. **Không để an toàn tắt âm thầm**: tắt cảm biến chỉ có hiệu lực tới lần bật nguồn sau, khởi động lại luôn bật cả hai. MQ9 hỏng (điện áp dưới 0,05 V hoặc từ 4,6 V trở lên suốt 10 giây sau khi làm nóng) bật cờ `gasFault`. Radar chưa từng gửi byte nào 30 giây sau khi bật nguồn và chân OT2 chưa từng lên cao thì bật cờ `radarSilent`. Lần đầu chưa có R0 thì `needsCalibration` bật cho tới khi người chủ động hiệu chuẩn; vẫn tự hiệu chuẩn tạm như hiện nay để có số đo.
7. **Hiệu chuẩn không chặn**: đo 2 giây chia thành nhiều bước trong vòng lặp, còi và Bluetooth vẫn chạy, cờ `calibrating` bật trong lúc đo.
8. **Trang web cũ**: giữ code sau cờ `ENABLE_WEB`, mặc định 0 để không tranh sóng với Bluetooth và không phát WiFi mật khẩu yếu. `platformio.ini` có môi trường `web` bật cờ này, biên dịch được.

### App iPhone

9. **Lớp thiết bị trừu tượng và bản mô phỏng**: mọi màn hình làm việc qua một giao diện `DeviceLink`, có hai bản: Bluetooth thật và **Mô phỏng**. Bản mô phỏng có các kịch bản: bình thường, khí tăng dần, khí nguy hiểm, người bị bỏ quên, nguy cấp, cảm biến hỏng, mất kết nối. Đây là cách chạy app trên Simulator, trong test, và cách demo khi không có mạch. Luôn có nhãn "Đang mô phỏng" trên màn chính, không thể nhầm với dữ liệu thật.
10. **Bluetooth thật chạy nền**: dò và nối thiết bị, nhớ thiết bị đã ghép, tự nối lại, khôi phục trạng thái khi iOS đánh thức app (`bluetooth-central`, state restoration), phát hiện mất tín hiệu khi 5 giây không có khung trạng thái dù còn kết nối. Khung sai phiên bản hiện yêu cầu cập nhật firmware.
11. **Nhắc khi rời xe**: nơi lắp là xe, đang nối thì mất kết nối 15 giây, không phải do người bấm ngắt: gửi thông báo khẩn "Bạn vừa rời xe? Hãy kiểm tra hàng ghế sau"; nếu khung cuối cùng cho thấy có người, thông báo nói rõ radar vừa thấy người. Hoạt động khi app ở nền và màn hình khoá. Nối lại trong 15 giây thì huỷ. Khi đã bật Báo người thân (mục 20), app ghi lại **vị trí đỗ xe** lúc mất kết nối (chỉ giữ vị trí gần nhất, trên máy).
12. **Màn Giám sát (màn chính)**: một cái nhìn là biết an toàn hay không: trạng thái lớn theo màu, nồng độ CO và khí cháy kèm ngưỡng, radar có người hay không kèm khoảng cách, chế độ (đang lái, đang chờ 30 giây đếm ngược, đang canh; hoặc Trong nhà), công tắc đỗ xe, tình trạng kết nối. Khi làm nóng, hiệu chuẩn, cảm biến tắt, cảm biến lỗi, mỗi trạng thái có cách hiển thị riêng rõ ràng.
13. **Màn báo động toàn màn hình**: tự chiếm màn hình khi có báo động, nói rõ chuyện gì đang xảy ra, số đo, và hướng dẫn từng bước theo mức: người bị bỏ quên, khí cảnh báo, khí nguy hiểm, nguy cấp. Có còi (kêu cả khi gạt nút im lặng), rung, đọc giọng tiếng Việt (tắt được), nút lớn "Đã kiểm tra xe" hoặc "Tắt tiếng 5 phút", nút gọi 115 (cấp cứu), 114 (cứu hoả) và người thân. Khi app ở nền: thông báo khẩn (time-sensitive) có tiếng còi riêng.
14. **Lịch sử**: biểu đồ CO và khí cháy theo 1 giờ, 24 giờ, 7 ngày (Swift Charts) kèm đường ngưỡng; danh sách sự kiện có giờ, gồm cả sự kiện đọc từ nhật ký thiết bị khi nối lại. Lưu trên máy, mẫu 10 giây một lần, giữ 7 ngày.
15. **Thiết bị**: trạng thái kết nối, phiên bản, cảm biến nào đang chạy, bật tắt từng cảm biến (tắt phải xác nhận, màn chính cảnh báo liên tục khi đang tắt), nơi lắp, tự đỗ xe, thử còi, quên thiết bị, chuyển sang mô phỏng. **Hiệu chuẩn có hướng dẫn**: nhắc ra nơi thoáng, kiểm tra đã làm nóng, chạy, báo kết quả.
16. **Người thân**: chọn tối đa 3 người từ danh bạ bằng bộ chọn của iOS (không cần quyền danh bạ), hiện trên màn báo động để gọi một chạm và là người nhận tin của Báo người thân qua Telegram, Zalo (mục 20, 21). Số điện thoại chỉ để gọi, không dùng để gửi tin.
17. **Bắt đầu lần đầu**: giới thiệu ngắn, xin quyền Bluetooth và Thông báo kèm lý do, nối thiết bị (kèm chỉ dẫn nhập mã ghép đôi) hoặc chọn dùng mô phỏng, chọn nơi lắp, thêm người thân (bỏ qua được).
18. **Nguyên lý cho buổi trình bày**: một màn giải thích bằng hình cách MQ9 đo khí, cách radar thấy nhịp thở, thuật toán chống báo nhầm, kèm số đo trực tiếp; và **giới hạn** của hệ thống nói thẳng: ppm chỉ là ước lượng, không thay thế thiết bị báo CO đạt chuẩn, phạm vi Bluetooth, xe tắt nguồn thì mạch cũng tắt nếu cấp từ ổ châm thuốc.

### Báo người thân qua Telegram, Zalo (bản 1.1)

20. **Tự báo người thân khi báo động nguy cấp** (mặc định tắt, bật ở màn Người thân):
    - **Khi nào gửi**: báo động mức người bị bỏ quên, khí nguy hiểm hoặc nguy cấp còn kéo dài **60 giây** mà người dùng chưa bấm "Đã kiểm tra xe" hay "Tắt tiếng 5 phút". Màn báo động hiện đếm ngược "Sẽ báo người thân sau 0:45" kèm nút "Huỷ báo người thân". Mỗi đợt báo động gửi tối đa một lần; báo động lên mức cao hơn thì gửi thêm một lần. Khí cảnh báo không gửi.
    - **Gửi cho ai**: mọi người thân đã nối bot (mục 21), không cần người bấm Gửi. App gọi thẳng API bot từ iPhone, **không có máy chủ riêng**. Hoạt động khi app ở nền và màn hình khoá trong lúc iPhone còn nối thiết bị (báo động tới qua Bluetooth đánh thức app; dùng tác vụ nền để kịp gửi).
    - **Nội dung** (tiếng Việt có dấu): tên người dùng, loại báo động, giờ, số đo chính, link bản đồ (Apple Maps và Google Maps, có toạ độ), lời nhắc gọi lại kèm số điện thoại người dùng nếu đã nhập. Telegram gửi thêm **ghim vị trí** (`sendLocation`) ngay sau tin chữ. Gửi văn bản thuần (không MarkdownV2/HTML, khỏi phải escape), cắt gọn trong giới hạn độ dài của từng nền tảng; có test cho tên dài, ký tự đặc biệt, emoji. Ví dụ: `⚠️ Xe An Toàn: radar thấy NGƯỜI BỊ BỎ QUÊN trong xe của Lan lúc 14:05. Vị trí: https://maps.apple.com/?ll=10.77,106.70 · Hãy gọi Lan ngay.`
    - **Vị trí**: vị trí hiện tại của iPhone; không lấy được trong 10 giây thì dùng vị trí đỗ xe đã ghi (mục 11) kèm giờ ghi; không có cả hai thì vẫn gửi, ghi "không xác định được vị trí". Xin quyền vị trí "Khi dùng app" lúc bật tính năng, có lời giải thích; không xin quyền "Luôn luôn" nếu cách khác làm được (CLBackgroundActivitySession hay tương đương khi đang nối thiết bị).
    - **Kết quả hiện cho người dùng**: màn báo động và Lịch sử ghi "Đã báo người thân lúc … (Telegram: 2, Zalo: 1)" hoặc "Không gửi được: …" (mất mạng, token sai, người thân chặn bot). Không gửi được thì thử lại tối đa 3 lần trong 2 phút, rồi nhắc người dùng tự gọi.
    - **Bật tính năng**: màn giải thích nói rõ tên người dùng, loại báo động và vị trí sẽ gửi qua máy chủ của Telegram (đặt ở nước ngoài) hay Zalo để tới người thân; người dùng phải đồng ý. Nút **"Gửi tin thử"** tới tất cả người thân đã nối; tin thử mời người thân bật thông báo cho bot. Nếu 30 ngày chưa gửi tin thử thành công, màn Người thân nhắc gửi lại. Tắt lúc nào cũng được.
    - **Giới hạn nói thẳng** (trên màn bật tính năng, màn Người thân, README): người thân chỉ nhận được khi có Telegram/Zalo, đã nối bot, không chặn bot và bật thông báo; iPhone phải còn nối thiết bị và có mạng. Đây là lớp nhắc thêm, không thay việc tự kiểm tra xe. Người thân nối mà chưa gửi tin thử thành công thì hiện "chưa xác nhận".
    - **Bản Mô phỏng**: không gọi API thật; dùng bộ gửi giả trong test và Thử Nghiệm Viên, màn báo động vẫn hiện đếm ngược và kết quả "Đã báo (mô phỏng)".
21. **Nối bot Telegram, Zalo** (người dùng tự tạo bot của mình, miễn phí; chọn một hay cả hai):
    - **Telegram**: hướng dẫn từng bước tạo bot qua @BotFather, dán token vào app; app kiểm token (`getMe`) và hiện tên bot.
    - **Zalo**: hướng dẫn tạo Zalo Bot (bot.zapps.me hoặc trang hiện hành của Zalo Bot Platform), dán token, app kiểm token. Agent đọc tài liệu chính thức của Zalo Bot Platform để lấy đúng địa chỉ API, cách lấy `chat_id`, giới hạn tin; ghi nguồn vào `docs/`.
    - **Nối người thân**: app hiện link (và mã QR) mở bot kèm mã nối ngắn; người thân mở bot và nhắn mã đó **một lần**. Telegram: mã nằm sẵn trong link `t.me/<bot>?start=<mã>`, người thân chỉ bấm Bắt đầu. Zalo không có tham số start nên người thân tự gõ mã (app hiện mã to, dễ đọc). Số liệu API đã đối chiếu ở `docs/BAO_NGUOI_THAN_BOT.md`. App đọc tin mới của bot (`getUpdates` hay tương đương, không dùng webhook) để lấy `chat_id` và tên, người dùng xác nhận gán cho người thân nào. Bot trả lời người thân một câu nói rõ họ sẽ nhận cảnh báo kèm vị trí và cách ngừng nhận (chặn bot hay nhắn "dừng"); việc người thân tự mở bot và nhắn mã là sự đồng ý của họ. Nếu Zalo Bot Platform không có cách đọc tin không cần webhook, việc tài liệu (T21) ghi rõ và bỏ phần Zalo khỏi đợt này, chỉ làm Telegram; không dựng máy chủ để thay. Mỗi người thân có tối đa một Telegram và một Zalo; một nhóm Telegram gia đình cũng nhận được.
    - **Bảo mật**: token và `chat_id` lưu trong **Keychain** của iPhone, không vào UserDefaults, log, Lịch sử hay bản sao lưu không mã hoá; ô token che chữ. Không gửi token đi đâu ngoài API của chính nền tảng đó. Mã nối dùng một lần, hết hạn sau 10 phút. Màn Người thân có nút "Gỡ bot" (xoá token, `chat_id` khỏi Keychain); README hướng dẫn thu hồi token (@BotFather `/token` tạo token mới, Zalo Bot Creator → Thiết lập) khi mất máy hay lộ token.
    - Lớp gửi có giao diện chung (`RelativeNotifier`) với bản Telegram, Zalo, giả; phần dựng nội dung, dựng yêu cầu HTTP, đọc phản hồi và lấy `chat_id` là hàm thuần có XCTest (dùng phản hồi mẫu, không gọi mạng thật).

### Tài liệu

19. **README viết lại**: nạp firmware (Arduino IDE gồm cài NimBLE-Arduino, và PlatformIO), nối dây, cấp nguồn khi xe tắt máy (dây thường trực hoặc pin dự phòng, kèm ước tính dòng tiêu thụ), cài app bằng Xcode lên iPhone, ghép đôi, kịch bản demo có mạch và không mạch, thử nghiệm an toàn.

## Không làm

- Không có máy chủ riêng, tài khoản người dùng, đám mây lưu dữ liệu, gửi SMS, Zalo OA hay ZNS, module SIM. Báo người thân chỉ qua bot Telegram, Zalo do người dùng tự tạo, app gọi thẳng (mục 20, 21).
- Ngoài tầm Bluetooth thì iPhone không nhận được cảnh báo nên **cũng không báo được người thân**; còi trên mạch là lớp báo động cuối. App, màn bật Báo người thân và README phải nói rõ điều này.
- Không dùng entitlement Critical Alerts: cần Apple duyệt riêng.
- Không làm Live Activity, widget, Apple Watch, CarPlay, iPad, Android.
- Không thêm phần cứng: nhiệt độ, GPS, relay hạ kính, OLED.
- Không cập nhật firmware qua mạng (OTA).
- Không tiếng Anh ở bản này; toàn bộ giao diện tiếng Việt.
- Không gỡ hay sửa thư mục `test-buzzer-mq9/`.
- Không gửi ứng dụng lên App Store hay TestFlight trong đợt này.

## Dữ liệu cá nhân

Số đo, sự kiện, người thân (tên, số điện thoại, `chat_id`), token bot và vị trí đỗ xe gần nhất chỉ lưu trên iPhone của người dùng (token, `chat_id` trong Keychain). Không có máy chủ của dự án. Khi đã bật Báo người thân (mục 20) và có báo động nguy cấp hay bấm Gửi tin thử, app gửi tên người dùng, loại báo động, giờ, số đo và toạ độ tới API của Telegram và/hoặc Zalo để chuyển tới người thân đã tự nối bot. Luật BVDLCN 2025: Telegram đặt máy chủ ở nước ngoài nên đây là chuyển dữ liệu ra nước ngoài do chính người dùng chọn; màn đồng ý nói rõ điều này trước khi bật. Chính sách quyền riêng tư và nhãn quyền riêng tư App Store (vị trí, thông tin liên hệ) cập nhật theo.

## Stack

- Firmware: C++ Arduino trên ESP32, PlatformIO, thư viện NimBLE-Arduino. Mở được bằng Arduino IDE: mọi tệp nằm phẳng trong `CarSafety/`.
- App: SwiftUI, Swift 6, iOS 17 trở lên, chỉ iPhone dọc. CoreBluetooth, Swift Charts, SwiftData, AVFoundation, UserNotifications, ContactsUI, CoreLocation, Security (Keychain), URLSession, CoreImage (mã QR). Không thêm thư viện ngoài, không SDK Telegram hay Zalo: gọi Bot API bằng HTTPS.

## Kiếm tiền

Miễn phí, không quảng cáo, không mua trong app. Dự án giáo dục.

## Chỉ số thành công

- Từ lúc mất Bluetooth tới khi hiện thông báo nhắc rời xe: không quá 20 giây khi màn hình khoá.
- Từ lúc firmware xác nhận báo động tới khi màn báo động hiện trên iPhone đang nối: không quá 2 giây.
- Kịch bản demo mô phỏng chạy trọn từ đầu tới cuối không cần mạch.
- Báo người thân: từ lúc hết 60 giây đếm ngược tới khi API Telegram/Zalo nhận tin: không quá 15 giây khi màn hình khoá và có mạng.

## Trang store

Chưa phát hành trong đợt này. Danh mục dự kiến Tiện ích, độ tuổi 4+, quốc gia Việt Nam.
