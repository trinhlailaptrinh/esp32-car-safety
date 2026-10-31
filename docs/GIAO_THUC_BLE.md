# Giao thức Bluetooth giữa ESP32 và iPhone (phiên bản 1)

Tài liệu gốc cho cả hai đầu. Đổi giao thức thì đổi ở đây trước, tăng số phiên bản, cập nhật `protocol/golden.txt`.

Mọi số nhiều byte là little-endian. BLE GATT, thư viện NimBLE-Arduino ở ESP32, CoreBluetooth ở iPhone.

## Quảng bá

- Tên: `XeAnToan-XXXX`, `XXXX` là 2 byte cuối địa chỉ MAC dạng hex chữ hoa.
- Quảng bá service UUID bên dưới, quảng bá lại ngay khi mất kết nối.

## Bảo mật

Ghép đôi có khoá, chế độ bonding, IO capability "chỉ hiện số" (ESP32 giữ mã tĩnh `BLE_PASSKEY` trong `config.h`, iPhone nhập mã trên hộp thoại của iOS). Ba đặc tính dưới đây đều yêu cầu mã hoá, nên iOS tự hiện hộp thoại nhập mã ở lần đọc đầu tiên.

## GATT

Service `7E1A0001-5A4E-4B8F-9C3D-2F6B1C0A7E01`

| Đặc tính | UUID | Quyền | Nội dung |
|---|---|---|---|
| Trạng thái | `7E1A0002-5A4E-4B8F-9C3D-2F6B1C0A7E01` | đọc, notify, mã hoá | Khung trạng thái 24 byte |
| Lệnh | `7E1A0003-5A4E-4B8F-9C3D-2F6B1C0A7E01` | ghi có phản hồi, mã hoá | 2 byte: mã lệnh, tham số |
| Nhật ký | `7E1A0004-5A4E-4B8F-9C3D-2F6B1C0A7E01` | đọc, mã hoá | Tối đa 16 sự kiện mới nhất |

ESP32 đặt MTU ưu tiên 185. Notify mỗi 1 giây, và ngay khi mức báo động đổi.

## Khung trạng thái (24 byte)

| Byte | Kiểu | Trường | Ghi chú |
|---|---|---|---|
| 0 | u8 | `version` | = 1. Khác 1 thì app báo "Cần cập nhật firmware", không suy đoán dữ liệu |
| 1 | u8 | `seq` | Tăng mỗi khung, quay vòng |
| 2 | u8 | `alarm` | 0 NONE, 1 GAS_WARN, 2 PERSON, 3 GAS_DANGER, 4 CRITICAL |
| 3 | u8 | `gasLevel` | 0 OK, 1 WARN, 2 DANGER |
| 4 | u8 | `flagsA` | bit0 parked, bit1 silenced, bit2 gasValid, bit3 present, bit4 gasOn, bit5 radarOn, bit6 gasFault, bit7 radarSilent |
| 5 | u8 | `flagsB` | bit0 placeHome, bit1 autoParkOn, bit2 needsCalibration, bit3 personAlarm, bit4 autoParked, bit5 calibrating; bit6, bit7 = 0 |
| 6–7 | u16 | `coPpm` | Bão hoà ở 65535 |
| 8–9 | u16 | `flammablePpm` | max(LPG, CH4), bão hoà ở 65535 |
| 10–11 | i16 | `distanceCm` | −1 = không có |
| 12–13 | u16 | `ratioX100` | Rs/R0 × 100 |
| 14–15 | u16 | `warmupSec` | Giây làm nóng còn lại |
| 16–17 | u16 | `graceSec` | Giây chờ sau khi đỗ xe còn lại |
| 18–19 | u16 | `voltMv` | Điện áp MQ9 đã quy về chân AO, mV |
| 20–23 | u32 | `uptimeSec` | Giây từ lúc bật nguồn |

Khung ngắn hơn 24 byte: bỏ qua. Khung dài hơn: đọc 24 byte đầu (để phiên bản nhỏ về sau thêm trường ở cuối).

## Lệnh (2 byte)

| Mã | Lệnh | Tham số |
|---|---|---|
| 1 | Đặt chế độ đỗ xe | 0 tắt, 1 bật |
| 2 | Xác nhận: có báo "người" thì coi như đã kiểm tra xe và tắt báo động; báo khí thì tắt tiếng 5 phút | 0 |
| 3 | Bật tắt cảm biến khí | 0, 1 |
| 4 | Bật tắt radar | 0, 1 |
| 5 | Hiệu chuẩn MQ9 | 0 |
| 6 | Đặt nơi lắp | 0 xe, 1 nhà |
| 7 | Bật tắt tự đỗ xe khi mất Bluetooth | 0, 1 |
| 8 | Thử còi và đèn 1 giây | 0 |

Mã lạ hoặc tham số ngoài miền: bỏ qua, không đổi trạng thái. Kết quả xem qua khung trạng thái và nhật ký.

## Nhật ký

Đầu khung 4 byte: `version` u8 = 1, `count` u8, `bootId` u16 (ngẫu nhiên mỗi lần bật nguồn). Sau đó `count` mục 8 byte, cũ trước mới sau:

| Byte | Kiểu | Trường |
|---|---|---|
| 0–3 | u32 | `uptimeSec` lúc xảy ra |
| 4 | u8 | `type` |
| 5 | u8 | `arg` |
| 6–7 | u16 | `value` |

| type | Sự kiện | arg | value |
|---|---|---|---|
| 1 | Mức báo động đổi | mức mới | CO ppm |
| 2 | Đổi chế độ đỗ xe | 0, 1 | 0 |
| 3 | Tự đỗ xe vì mất Bluetooth | 0 | 0 |
| 4 | Người xác nhận | 0 nút, 1 app | mức báo động lúc đó |
| 5 | Hiệu chuẩn | 1 đạt, 0 lỗi | R0 × 100 |
| 6 | Bật tắt cảm biến | 0 khí, 1 radar | 0, 1 |
| 7 | Bật nguồn | 0 | 0 |
| 8 | Lỗi cảm biến | 0 khí, 1 radar | 0 |

Nhật ký nằm trong RAM, mất khi tắt nguồn. App đổi `uptimeSec` ra giờ thật theo `uptimeSec` của khung trạng thái mới nhất, và tránh trùng bằng (`bootId`, `uptimeSec`, `type`).

## Mẫu đối chiếu

`protocol/golden.txt` chứa các khung mẫu dạng hex kèm giá trị mong đợi. Test C++ và Swift cùng đọc đúng tệp này (Swift chép nguyên văn vào bộ test), nên hai đầu không thể lệch nhau mà test vẫn xanh.
