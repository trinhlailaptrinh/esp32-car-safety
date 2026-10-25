#pragma once
#include <Arduino.h>

struct RadarState {
  bool present;        // KẾT LUẬN: có người
  bool uartPresent;    // theo dữ liệu UART
  bool pinPresent;     // theo chân OT2
  bool uartAlive;      // đang nhận được dữ liệu UART
  int  distanceCm;     // khoảng cách mục tiêu (cm), -1 nếu không rõ
};

void radarBegin();
void radarUpdate();   // gọi liên tục trong loop()
const RadarState& radarGet();
