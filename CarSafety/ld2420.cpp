// Đọc radar HLK-LD2420 (24GHz). Hỗ trợ 2 kiểu dữ liệu UART:
//  1) Chế độ văn bản (mặc định):  "ON", "OFF", "Range 123"
//  2) Chế độ khung nhị phân:  F4 F3 F2 F1 | len(2) | presence(1) | dist(2) | ... | F8 F7 F6 F5
// và chân OT2 (mức cao khi có người). Phân tích dữ liệu nằm ở radar_parser.cpp.
#include "ld2420.h"
#include "config.h"
#include "radar_parser.h"

static RadarState st = { false, false, false, false, -1, false };
static RadarParser parser;
static uint32_t lastRxMs = 0;

void radarBegin() {
  radarParserInit(parser);
  Serial2.begin(LD2420_BAUD, SERIAL_8N1, PIN_LD_RX, PIN_LD_TX);
#if USE_LD_OUT_PIN
  pinMode(PIN_LD_OUT, INPUT_PULLDOWN);
#endif
}

void radarUpdate() {
  while (Serial2.available()) {
    st.everActive = true;
    if (radarParserFeed(parser, (uint8_t)Serial2.read())) lastRxMs = millis();
  }
  st.uartPresent = parser.present;
  st.distanceCm = parser.distanceCm;

  st.uartAlive = lastRxMs != 0 && (millis() - lastRxMs < RADAR_TIMEOUT_MS);
  // Giữ trạng thái cuối cùng mà radar báo (radar có thể im lặng khi trạng thái không đổi).
  // Nếu mất kết nối khi đang "ON" thì vẫn coi là có người: báo nhầm an toàn hơn bỏ sót.
  bool uartSays = st.uartPresent;

#if USE_LD_OUT_PIN
  st.pinPresent = digitalRead(PIN_LD_OUT) == HIGH;
#else
  st.pinPresent = false;
#endif
  if (st.pinPresent) st.everActive = true;
  st.present = uartSays || st.pinPresent;
}

const RadarState& radarGet() { return st; }
