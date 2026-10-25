// Đọc radar HLK-LD2420 (24GHz). Hỗ trợ 2 kiểu dữ liệu UART:
//  1) Chế độ văn bản (mặc định):  "ON", "OFF", "Range 123"
//  2) Chế độ khung nhị phân:  F4 F3 F2 F1 | len(2) | presence(1) | dist(2) | ... | F8 F7 F6 F5
// và chân OT2 (mức cao khi có người).
#include "ld2420.h"
#include "config.h"

static RadarState st = { false, false, false, false, -1 };
static uint32_t lastRxMs = 0;

static char line[32];
static uint8_t lineLen = 0;

static uint32_t hdr = 0;           // 4 byte gần nhất để dò header
static bool binActive = false;
static uint8_t binBuf[64];
static uint8_t binLen = 0;
static uint16_t binExpect = 0;

static void handleLine() {
  line[lineLen] = 0;
  if (strcmp(line, "ON") == 0) {
    st.uartPresent = true;
  } else if (strcmp(line, "OFF") == 0) {
    st.uartPresent = false;
    st.distanceCm = -1;
  } else if (strncmp(line, "Range", 5) == 0) {
    st.distanceCm = atoi(line + 5);
    st.uartPresent = true;
  } else {
    return;   // dòng lạ, bỏ qua
  }
  lastRxMs = millis();
}

static void handleBinFrame() {
  // binBuf: [lenL lenH presence distL distH ...]
  if (binLen < 5) return;
  st.uartPresent = binBuf[2] != 0;
  st.distanceCm = st.uartPresent ? (binBuf[3] | (binBuf[4] << 8)) : -1;
  lastRxMs = millis();
}

static void feed(uint8_t b) {
  hdr = (hdr << 8) | b;

  if (binActive) {
    binBuf[binLen++] = b;
    if (binLen == 2) {
      binExpect = binBuf[0] | (binBuf[1] << 8);
      if (binExpect > sizeof(binBuf) - 6) binActive = false;   // độ dài vô lý
    } else if (binLen > 2 && binLen >= 2 + binExpect + 4) {
      if (hdr == 0xF8F7F6F5) handleBinFrame();   // đúng footer
      binActive = false;
    }
    if (binLen >= sizeof(binBuf)) binActive = false;
    return;
  }

  if (hdr == 0xF4F3F2F1) {   // bắt đầu khung nhị phân
    binActive = true;
    binLen = 0;
    lineLen = 0;
    return;
  }

  if (b == '\n' || b == '\r') {
    if (lineLen) handleLine();
    lineLen = 0;
  } else if (b >= 32 && b < 127) {
    if (lineLen < sizeof(line) - 1) line[lineLen++] = (char)b;
  } else {
    lineLen = 0;   // byte nhị phân khác (ví dụ khung trả lời lệnh) -> bỏ
  }
}

void radarBegin() {
  Serial2.begin(LD2420_BAUD, SERIAL_8N1, PIN_LD_RX, PIN_LD_TX);
#if USE_LD_OUT_PIN
  pinMode(PIN_LD_OUT, INPUT_PULLDOWN);
#endif
}

void radarUpdate() {
  while (Serial2.available()) feed((uint8_t)Serial2.read());

  st.uartAlive = lastRxMs != 0 && (millis() - lastRxMs < RADAR_TIMEOUT_MS);
  // Giữ trạng thái cuối cùng mà radar báo (radar có thể im lặng khi trạng thái không đổi).
  // Nếu mất kết nối khi đang "ON" thì vẫn coi là có người: báo nhầm an toàn hơn bỏ sót.
  bool uartSays = st.uartPresent;

#if USE_LD_OUT_PIN
  st.pinPresent = digitalRead(PIN_LD_OUT) == HIGH;
#else
  st.pinPresent = false;
#endif
  st.present = uartSays || st.pinPresent;
}

const RadarState& radarGet() { return st; }
