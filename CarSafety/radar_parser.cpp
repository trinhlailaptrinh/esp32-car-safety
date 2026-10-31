#include "radar_parser.h"
#include <string.h>

static const uint32_t FRAME_HEADER = 0xF4F3F2F1;
static const uint32_t FRAME_FOOTER = 0xF8F7F6F5;
static const uint16_t FRAME_LEN_BYTES = 2;
static const uint16_t FRAME_FOOTER_BYTES = 4;
static const uint16_t FRAME_MIN_PAYLOAD = 3;   // presence + khoảng cách 2 byte
static const uint16_t FRAME_MAX_PAYLOAD = RADAR_FRAME_MAX - FRAME_LEN_BYTES - FRAME_FOOTER_BYTES;

void radarParserInit(RadarParser& p) {
  p = RadarParser{};
  p.distanceCm = -1;
}

// Sau "Range": dấu cách, ít nhất một chữ số, có thể thêm dấu cách, rồi hết dòng
static bool parseRange(const char* s, int& cm) {
  while (*s == ' ') s++;
  if (*s < '0' || *s > '9') return false;
  long v = 0;
  for (; *s >= '0' && *s <= '9'; s++) {
    v = v * 10 + (*s - '0');
    if (v > RADAR_MAX_CM) return false;
  }
  while (*s == ' ') s++;
  if (*s != 0) return false;
  cm = (int)v;
  return true;
}

static bool handleLine(RadarParser& p) {
  p.line[p.lineLen] = 0;
  if (strcmp(p.line, "ON") == 0) {
    p.present = true;
    return true;
  }
  if (strcmp(p.line, "OFF") == 0) {
    p.present = false;
    p.distanceCm = -1;
    return true;
  }
  if (strncmp(p.line, "Range", 5) == 0) {
    int cm;
    if (!parseRange(p.line + 5, cm)) return false;
    p.present = true;
    p.distanceCm = cm;
    return true;
  }
  return false;   // dòng lạ, bỏ qua
}

static bool feedFrame(RadarParser& p, uint8_t b) {
  p.bin[p.binLen++] = b;
  if (p.binLen < FRAME_LEN_BYTES) return false;
  if (p.binLen == FRAME_LEN_BYTES) {
    p.binExpect = (uint16_t)(p.bin[0] | (p.bin[1] << 8));
    // Quá ngắn thì byte footer sẽ bị đọc thành dữ liệu; quá dài thì không vừa bộ đệm
    if (p.binExpect < FRAME_MIN_PAYLOAD || p.binExpect > FRAME_MAX_PAYLOAD) p.binActive = false;
    return false;
  }
  if (p.binLen < FRAME_LEN_BYTES + p.binExpect + FRAME_FOOTER_BYTES) return false;

  p.binActive = false;
  if (p.hdr != FRAME_FOOTER) return false;
  p.present = p.bin[2] != 0;
  const int d = p.bin[3] | (p.bin[4] << 8);
  p.distanceCm = (p.present && d <= RADAR_MAX_CM) ? d : -1;
  return true;
}

bool radarParserFeed(RadarParser& p, uint8_t b) {
  p.hdr = (p.hdr << 8) | b;

  // Dò header cả khi đang đọc khung dở: khung bị cắt không được nuốt mất khung sau
  if (p.hdr == FRAME_HEADER) {
    p.binActive = true;
    p.binLen = 0;
    p.lineLen = 0;
    p.lineOverflow = false;
    return false;
  }
  if (p.binActive) return feedFrame(p, b);

  if (b == '\n' || b == '\r') {
    const bool ok = p.lineLen > 0 && !p.lineOverflow && handleLine(p);
    p.lineLen = 0;
    p.lineOverflow = false;
    return ok;
  }
  if (b >= 32 && b < 127) {
    if (p.lineLen < RADAR_LINE_MAX - 1) p.line[p.lineLen++] = (char)b;
    else p.lineOverflow = true;
  } else {
    p.lineLen = 0;   // byte nhị phân khác (ví dụ khung trả lời lệnh) -> bỏ
    p.lineOverflow = false;
  }
  return false;
}
