#pragma once
#include <Arduino.h>

struct GasReading {
  float voltage;      // điện áp ngõ ra cảm biến (V), đã nhân hệ số chia áp
  float rs;           // điện trở cảm biến (kOhm)
  float ratio;        // Rs/R0
  float co;           // CO (ppm, ước lượng)
  float lpg;          // LPG (ppm, ước lượng)
  float ch4;          // CH4 / khí metan (ppm, ước lượng)
  bool  doTriggered;  // chân DO của module đang báo
  bool  valid;        // đã làm nóng xong và đã có R0
};

void mq9Begin();
void mq9Update();                 // gọi liên tục trong loop()
const GasReading& mq9Get();
bool mq9WarmedUp();
uint32_t mq9WarmupRemainingSec();
bool mq9Calibrate();              // đo R0 trong KHÔNG KHÍ SẠCH, lưu vào bộ nhớ flash
float mq9GetR0();
