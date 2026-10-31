#pragma once
#include <Arduino.h>
#include "engine.h"

extern Engine sys;

// Các hành động (dùng chung cho nút nhấn và trang web)
void actionSetParked(bool parked);
void actionAcknowledge();                  // báo "người": đã kiểm tra xe; báo khí: tắt tiếng
bool actionCalibrate();                    // bắt đầu đo, không chặn; true = đã bắt đầu, kết quả báo bằng còi
void actionSetSensor(bool gas, bool on);   // gas = true: MQ9, false: radar
void actionSetPlace(bool home);            // lưu qua mất điện
void actionSetAutoPark(bool on);           // lưu qua mất điện
void settingsBegin();                      // đọc nơi lắp, tự đỗ xe đã lưu và khởi tạo engine
bool isSilenced();
