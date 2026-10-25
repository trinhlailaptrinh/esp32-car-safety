#pragma once
#include <Arduino.h>

void buzzerBegin();
void buzzerPattern(uint16_t onMs, uint16_t offMs);   // onMs = 0 -> tắt
void buzzerChirp(uint8_t times);                    // kêu bíp ngắn n lần (phản hồi nút nhấn)
void buzzerUpdate();                                // gọi liên tục trong loop()
bool buzzerPhaseOn();                               // đang ở pha "kêu" của mẫu báo động
