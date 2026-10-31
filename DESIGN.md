# Thiết kế: Cụm đồng hồ táp-lô

> Sinh từ `design/tokens.json` bởi Xưởng App (ADR 0030). Chỉnh trong tab Thiết kế của app Xưởng, không sửa tay.

**Cảm giác:** Người dùng thấy một mặt đồng hồ tròn lớn, hai kim nằm thấp, đều nhau và một dãy đèn báo đang tắt. Họ đọc độ cao của kim như đọc đồng hồ xe, rồi gạt Đỗ xe bằng ngón cái.

**Mở app lên:** Bạn mở app, một mặt đồng hồ tròn lớn hiện ra, vạch khắc nhỏ chạy quanh mép như trên táp-lô xe sang. Khi nối được thiết bị, hai kim quét lên hết cỡ rồi rơi về chỗ có quán tính, dãy đèn báo chớp sáng trắng một lần như lúc bạn vặn chìa khóa, cho biết mọi thứ còn sống. Bình thường cả mặt đồng hồ không có một chút màu nào, chữ An toàn nằm yên giữa vòng tròn. Bạn gạt Đỗ xe, nghe một tiếng cạch chắc tay qua rung, kim giây mảnh chạy một vòng 30 giây quanh mép. Nếu kim vượt vạch, vùng vạch khắc vốn chỉ là nét khắc mới bừng lên màu, cả mặt đồng hồ đổi sắc, và vì trước đó chưa từng có màu nên bạn giật mình ngay.

**Màn chính:** Màn Giám sát: chỉ một cái liếc là biết xe hoặc nhà có an toàn không, qua trạng thái lớn, nồng độ CO và khí cháy so với ngưỡng, radar có người kèm khoảng cách, chế độ hiện tại và tình trạng kết nối. Thao tác trực tiếp là gạt công tắc Đỗ xe bằng ngón cái; khi có báo động, màn này nhường chỗ cho màn báo động toàn màn hình với nút xác nhận, tắt tiếng và gọi khẩn cấp. iPhone dọc, mặt đồng hồ tròn gần kín chiều ngang, chiếm khoảng 55% chiều cao và nằm ở nửa trên. Cung trái là CO, cung phải là khí cháy, đối xứng nhau, đều chạy từ đáy lên đỉnh. Giữa vòng tròn là chữ AN TOÀN cỡ khoảng 44 điểm, dưới đó là chế độ, ở chế độ chờ thì có số đếm ngược. Hai số đo chữ đơn cách khoảng 36 điểm nằm dưới đồng hồ, trái và phải, kèm nhãn và ngưỡng nhỏ. Tiếp theo là dãy đèn báo khắc chìm: Người, Kết nối, Đỗ xe, Cảm biến, mỗi đèn có hình riêng và chữ riêng ngay bên dưới. Công tắc Đỗ xe rộng hết màn, đặt trong tầm ngón cái ngay trên thanh tab. Nhãn Đang mô phỏng in cố định trên mặt đồng hồ, như dòng chữ khắc của nhà sản xuất nhưng đặt trong khung đậm. Ban ngày theo chế độ sáng, mặt số trắng để đọc ngoài nắng; ban đêm mặt số đen, chữ sáng dịu, không chói trong xe tối. Khi chọn cỡ chữ lớn, số đo xuống dòng riêng còn mặt đồng hồ giữ nguyên hình.

**Khoảnh khắc:**

- Mỗi khi nối thiết bị: kim quét hết thang rồi về chỗ, đèn báo sáng trắng một lần trong dưới một giây; chế độ giảm chuyển động thì bỏ phần quét.
- Kim vượt vạch cảnh báo: vùng vạch khắc bừng sáng từ vị trí kim lan dần ra, máy rung hai nhịp, chữ giữa đồng hồ đổi ngay sang tên nguy cơ kèm dấu hình dạng.
- Báo người bị bỏ quên: đèn báo Người sáng đỏ, mặt đồng hồ thu nhỏ lên phía trên nhường chỗ cho các bước hướng dẫn, còn nút Đã kiểm tra xe mọc lên từ cạnh dưới màn hình ngay dưới ngón cái.

**Neo vào:** Đồng hồ và dụng cụ cơ — Chủ dự án muốn sự tin cậy của đồng hồ trên táp-lô ô tô cao cấp, nên hướng này đi thẳng vào đó. Người Việt lái xe nào cũng đọc được kim và vạch mà không cần học, và thói quen 'kim nằm thấp là ổn' được đem dùng lại nguyên vẹn.

**Dấu ấn riêng của app:** Mặt đồng hồ đôi vẽ bằng Canvas: vòng tròn tâm giữa, hai cung đối xứng, mỗi cung đi từ vị trí 7 giờ lên 11 giờ bên trái và từ 5 giờ lên 1 giờ bên phải, cùng 40 vạch khắc. Thang chia đoạn tỉ lệ 60/30/10 cho cả hai khí (0 tới cảnh báo, cảnh báo tới nguy hiểm, trên nguy hiểm), nên vạch cảnh báo của CO và khí cháy nằm cùng độ cao, tạo một đường chân trời chung: kim dưới đường là ổn, trên đường là có chuyện. Kim là đoạn ngắn 28 điểm cắm từ mép vào trong, không đi qua tâm để chừa chỗ cho chữ, chuyển động có quán tính lò xo và tắt dần. Vùng nguy hiểm khắc bằng vạch đôi dày gấp đôi nên vẫn nhận ra khi không có màu. Mép ngoài có một vòng kim giây mảnh dùng cho đếm ngược 30 giây.

**Trường phái:** gốc Apple, có cá tính. Dùng điều khiển gốc của SwiftUI, cỡ chữ động, chế độ tối, SF Symbols theo
Human Interface Guidelines; cá tính nằm ở token dưới đây và giọng văn.

## Bố cục theo máy và luật chống lối mòn AI

- **iPhone:** iPhone cầm một tay: hành động chính trong tầm ngón cái ở nửa dưới; điều hướng bằng thanh tab hay ngăn xếp; nội dung chính chiếm phần lớn màn, không chia cột.

1. **Thứ bậc:** phần tử quan trọng nhất của màn lớn gấp ≥ 3 lần chữ phụ (nheo mắt 3 giây vẫn thấy ngay). Nhãn mục dùng
   `.themeSectionHeader()`; con số đếm, thời gian, điểm số dùng `Theme.numeric(...)`.
2. **Vai phông:** chữ đọc (tên, câu, nút) dùng `Theme.body`; tiêu đề `Theme.title`; chỉ số và nhãn `Theme.numeric`.
3. **Lối mòn AI bị cấm:**
   - Danh sách mà dòng nào cũng có `Circle().fill(accent.opacity(0.15))` bọc SF Symbol.
   - Bọc thẻ mọi thứ: xếp chồng hàng loạt `RoundedRectangle` đều nhau; tối đa 3–4 `.themeCard()` mỗi màn, không lồng thẻ.
   - Bảng thống kê giả: 3 ô số liệu bịa ở đầu màn khi đặc tả không yêu cầu.
   - Bỏ quên dấu ấn riêng: dấu ấn ở trên phải vẽ thật bằng `Canvas`, `Path`, hình học.
   - Màn rộng (iPad, Mac) chỉ có một cột danh sách kéo hết chiều ngang với khoảng trống lớn phía dưới.

## Luật cho agent

- Bố cục theo kiểu **instrument** (dụng cụ đo (số đơn cách, vạch chia, lưới)); dấu ấn riêng ở trên phải xuất hiện ở màn hình chính.
- Màn chính (app tiện ích (ghi chép, theo dõi, công cụ)) dựng theo mục "Màn chính" ở trên; các khoảnh khắc là phần của tính năng, không bỏ.
- Màu, chữ, bo góc, khoảng cách, chuyển động lấy từ `Theme` (`App/Design/Theme.swift`). Không ghi cứng `Color(red:)`, mã hex,
  `.font(.system(size:))`; cần màu mới thì báo lại, đừng tự thêm.
- Chữ dùng `Theme.title(...)` / `Theme.body(...)` theo cỡ chữ động; kiểm giao diện ở cỡ chữ lớn nhất còn đọc được.
- Nút chính `.buttonStyle(PrimaryButtonStyle())`; thẻ nội dung `.themeCard()`; đường kẻ mảnh `.themeHairline()`; nhãn mục `.themeSectionHeader()`; số động `.themeNumeric()`; vùng chạm tối thiểu `Theme.minTapSize`.
- Biểu tượng SF Symbols với `.symbolVariant(Theme.symbolVariant)`; chuyển động `withAnimation(Theme.animation)`.
- Giọng văn: Như chữ khắc trên thiết bị: ít từ, đúng đơn vị; riêng lúc nguy hiểm thì nói thành câu đầy đủ. Ví dụ: 'CO 240 ppm. Tắt máy, mở cửa, ra ngoài ngay.'
- Minh hoạ: Không có minh hoạ. Hình ảnh duy nhất là mặt đồng hồ và các đèn báo vẽ bằng code; màn Nguyên lý dùng lại vạch khắc và kim cho các sơ đồ.

## Token

| Màu | Sáng | Tối |
|---|---|---|
| background | `#E9E9E6` | `#050606` |
| surface | `#F8F8F6` | `#121415` |
| text | `#101112` | `#F4F5F2` |
| secondaryText | `#55585B` | `#8F9598` |
| accent | `#24282C` | `#E8ECEA` |
| onAccent | `#F8F8F6` | `#101213` |

Chữ tiêu đề: Inter (semibold) · chữ nội dung: Inter ·
số và nhãn: JetBrains Mono ·
bố cục instrument (dụng cụ đo (số đơn cách, vạch chia, lưới)) · hình khối bo mềm, không viền ·
bo góc 14 pt · khoảng cách compact (12 pt) · chuyển động lively ·
biểu tượng outline

Chiến lược màu: Đơn sắc tuyệt đối khi bình thường: mặt số trắng xám ban ngày, đen sâu ban đêm, kim và nút cùng màu mực, không có một màu nhấn nào. Hổ phách #F2A900 kèm chữ đen và đỏ #C8102E kèm chữ trắng chỉ tồn tại ở vùng vạch, đèn báo và mặt số khi kim thật sự vượt ngưỡng, luôn kèm hình dạng và chữ. Chế độ tối giảm độ chói của mặt số bằng các lớp đen rất gần nhau, ánh sáng chỉ nằm ở chữ, vạch và kim.

Phông nhúng nằm ở `App/Resources/Fonts` kèm giấy phép OFL (được nhúng vào app bán; giữ tệp OFL-*.txt).

## Tham khảo

Học từ cụm đồng hồ của xe Đức cao cấp nghi thức tự kiểm tra lúc mở máy và kỷ luật màu đèn báo; học từ Home Assistant cách gói nhiều trạng thái thiết bị vào một màn điều khiển dễ đọc.

- [Home Assistant](https://github.com/home-assistant/iOS) (Apache-2.0, được chép mã nếu ghi nguồn): Bảng điều khiển, thẻ trạng thái, widget, Apple Watch
