#pragma once
// Phân tích dữ liệu UART của radar HLK-LD2420: logic thuần, nạp từng byte. Hai kiểu dữ liệu:
//  1) Văn bản (mặc định): "ON", "OFF", "Range 123"
//  2) Khung nhị phân: F4 F3 F2 F1 | len(2) | presence(1) | dist(2) | ... | F8 F7 F6 F5
#include <stdint.h>
#include "config.h"

struct RadarParser {
  // Bộ nhớ trong, không đọc trực tiếp
  char     line[RADAR_LINE_MAX];
  uint8_t  lineLen;
  bool     lineOverflow;        // dòng hiện tại dài quá bộ đệm: cả dòng bị bỏ
  uint32_t hdr;                 // 4 byte gần nhất để dò header và footer
  bool     binActive;
  uint8_t  binLen;
  uint16_t binExpect;
  uint8_t  bin[RADAR_FRAME_MAX];   // [lenL lenH presence distL distH ... footer]

  // Kết quả, giữ nguyên giữa các lần có dữ liệu hợp lệ
  bool present;
  int  distanceCm;              // -1 nếu không rõ
};

void radarParserInit(RadarParser& p);

// Trả true khi byte này hoàn tất một dòng hoặc một khung hợp lệ
bool radarParserFeed(RadarParser& p, uint8_t b);
