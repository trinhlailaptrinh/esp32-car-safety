#pragma once
// Lớp NimBLE mỏng theo docs/GIAO_THUC_BLE.md. Chỉ chuyển byte; quyết định nằm ở engine và ble_logic.
#include <stddef.h>
#include <stdint.h>
#include "protocol.h"

bool bleBegin(const CommandHandlers& handlers);   // false: không có Bluetooth, còi và đèn vẫn chạy
void bleProcessCommands();                        // gọi trong loop(): lệnh chạy ở vòng lặp chính, không ở tác vụ NimBLE
bool bleConnected();                              // đang nối và đã ghép đôi có mã
void bleSetStatus(const uint8_t frame[STATUS_FRAME_SIZE]);   // cập nhật giá trị đọc, notify nếu đang nối
void bleSetLog(const uint8_t* data, size_t len);
