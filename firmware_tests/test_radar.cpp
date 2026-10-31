// Test bộ phân tích dữ liệu LD2420: nạp từng byte như đọc từ UART.
#include <stddef.h>
#include <string.h>
#include "check.h"
#include "config.h"
#include "radar_parser.h"

namespace {

// Trả số lần bộ phân tích báo có dữ liệu hợp lệ
int feed(RadarParser& p, const uint8_t* data, size_t n) {
  int valid = 0;
  for (size_t i = 0; i < n; i++)
    if (radarParserFeed(p, data[i])) valid++;
  return valid;
}

int feedText(RadarParser& p, const char* s) { return feed(p, (const uint8_t*)s, strlen(s)); }

const uint8_t VALID_FRAME[] = {0xF4, 0xF3, 0xF2, 0xF1, 0x03, 0x00, 0x01, 0x2C, 0x01, 0xF8, 0xF7, 0xF6, 0xF5};

void testTextLines() {
  RadarParser p;
  radarParserInit(p);
  CHECK(!p.present);
  CHECK_EQ(p.distanceCm, -1);

  CHECK_EQ(feedText(p, "ON\r\n"), 1);
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, -1);

  CHECK_EQ(feedText(p, "Range 123\r\n"), 1);
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, 123);

  CHECK_EQ(feedText(p, "OFF\n"), 1);
  CHECK(!p.present);
  CHECK_EQ(p.distanceCm, -1);

  CHECK_EQ(feedText(p, "Range 0\n"), 1);   // sát radar vẫn là có người
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, 0);
}

void testResultOnlyAtEndOfLine() {
  RadarParser p;
  radarParserInit(p);
  CHECK_EQ(feedText(p, "ON"), 0);
  CHECK(!p.present);
  CHECK_EQ(feedText(p, "\n"), 1);
  CHECK(p.present);
}

void testBadTextLinesChangeNothing() {
  RadarParser p;
  radarParserInit(p);
  feedText(p, "Range 50\n");
  CHECK_EQ(feedText(p, "HELLO\n"), 0);
  CHECK_EQ(feedText(p, "Range\n"), 0);
  CHECK_EQ(feedText(p, "Range abc\n"), 0);
  CHECK_EQ(feedText(p, "Range -5\n"), 0);
  CHECK_EQ(feedText(p, "Range 12x\n"), 0);
  CHECK_EQ(feedText(p, "Range 99999999999999999999\n"), 0);
  CHECK_EQ(feedText(p, "ONN\n"), 0);
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, 50);
}

void testBinaryFrame() {
  RadarParser p;
  radarParserInit(p);
  CHECK_EQ(feed(p, VALID_FRAME, sizeof(VALID_FRAME)), 1);
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, 300);

  const uint8_t empty[] = {0xF4, 0xF3, 0xF2, 0xF1, 0x03, 0x00, 0x00, 0x2C, 0x01, 0xF8, 0xF7, 0xF6, 0xF5};
  CHECK_EQ(feed(p, empty, sizeof(empty)), 1);
  CHECK(!p.present);
  CHECK_EQ(p.distanceCm, -1);
}

void testBinaryFrameWithExtraPayload() {
  RadarParser p;
  radarParserInit(p);
  const uint8_t frame[] = {0xF4, 0xF3, 0xF2, 0xF1, 0x05, 0x00, 0x01, 0x64, 0x00, 0xAA, 0xBB, 0xF8, 0xF7, 0xF6, 0xF5};
  CHECK_EQ(feed(p, frame, sizeof(frame)), 1);
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, 100);
}

void testLargestAllowedFrameFits() {
  RadarParser p;
  radarParserInit(p);
  uint8_t frame[4 + RADAR_FRAME_MAX];
  memset(frame, 0, sizeof(frame));
  const uint8_t head[] = {0xF4, 0xF3, 0xF2, 0xF1, RADAR_FRAME_MAX - 6, 0x00, 0x01, 0x10, 0x00};
  memcpy(frame, head, sizeof(head));
  const uint8_t foot[] = {0xF8, 0xF7, 0xF6, 0xF5};
  memcpy(frame + sizeof(frame) - 4, foot, 4);
  CHECK_EQ(feed(p, frame, sizeof(frame)), 1);
  CHECK_EQ(p.distanceCm, 16);
}

void testWrongFooterDropped() {
  RadarParser p;
  radarParserInit(p);
  uint8_t frame[sizeof(VALID_FRAME)];
  memcpy(frame, VALID_FRAME, sizeof(frame));
  frame[sizeof(frame) - 1] = 0x00;
  CHECK_EQ(feed(p, frame, sizeof(frame)), 0);
  CHECK(!p.present);
  CHECK_EQ(p.distanceCm, -1);

  CHECK_EQ(feedText(p, "ON\n"), 1);   // bị bỏ rồi vẫn đọc được dữ liệu kế tiếp
  CHECK(p.present);
}

void testFrameTooShortForPayload() {
  RadarParser p;
  radarParserInit(p);
  // Độ dài 0: footer không được đọc nhầm thành "có người"
  const uint8_t frame[] = {0xF4, 0xF3, 0xF2, 0xF1, 0x00, 0x00, 0xF8, 0xF7, 0xF6, 0xF5};
  CHECK_EQ(feed(p, frame, sizeof(frame)), 0);
  CHECK(!p.present);
  CHECK_EQ(p.distanceCm, -1);
}

void testAbsurdLengthStaysInBuffer() {
  const uint16_t lengths[] = {RADAR_FRAME_MAX - 5, 0x0100, 0xFFFF};
  for (uint16_t len : lengths) {
    RadarParser p;
    radarParserInit(p);
    const uint8_t head[] = {0xF4, 0xF3, 0xF2, 0xF1, (uint8_t)(len & 0xFF), (uint8_t)(len >> 8)};
    CHECK_EQ(feed(p, head, sizeof(head)), 0);
    for (int i = 0; i < 1000; i++) {
      CHECK_EQ(radarParserFeed(p, 0x01), false);
      CHECK(p.binLen <= RADAR_FRAME_MAX);
    }
    // Các trường nằm sau bộ đệm vẫn nguyên, và dòng kế tiếp đọc đúng
    CHECK(!p.present);
    CHECK_EQ(p.distanceCm, -1);
    CHECK_EQ(feedText(p, "\nRange 42\n"), 1);
    CHECK_EQ(p.distanceCm, 42);
  }
}

void testCutFrameDoesNotSwallowNextFrame() {
  RadarParser p;
  radarParserInit(p);
  const uint8_t cut[] = {0xF4, 0xF3, 0xF2, 0xF1, 0x20, 0x00, 0x01};   // mất phần cuối
  CHECK_EQ(feed(p, cut, sizeof(cut)), 0);
  CHECK_EQ(feed(p, VALID_FRAME, sizeof(VALID_FRAME)), 1);
  CHECK_EQ(p.distanceCm, 300);
}

void testGarbageBetweenLines() {
  RadarParser p;
  radarParserInit(p);
  const uint8_t junk[] = {0x00, 0xFF, 0x80, 0xF4, 0xF3, 0x7F};
  feed(p, junk, sizeof(junk));
  CHECK_EQ(feedText(p, "ON\n"), 1);
  CHECK(p.present);

  feedText(p, "Ran");                   // dòng dở bị byte rác cắt ngang
  feed(p, junk, sizeof(junk));
  CHECK_EQ(feedText(p, "Range 77\n"), 1);
  CHECK_EQ(p.distanceCm, 77);

  feedText(p, "OF");                    // phần còn lại sau rác không ghép với phần trước
  feed(p, junk, 1);
  CHECK_EQ(feedText(p, "F\n"), 0);
  CHECK(p.present);
}

void testPrintableGarbageLineOnlyCostsThatLine() {
  RadarParser p;
  radarParserInit(p);
  CHECK_EQ(feedText(p, "x#%q\n"), 0);
  CHECK_EQ(feedText(p, "OFF\n"), 1);
  CHECK(!p.present);
}

void testVeryLongLine() {
  RadarParser p;
  radarParserInit(p);
  // Phần đầu là dòng hợp lệ nhưng cả dòng quá dài: không được nhận
  CHECK_EQ(feedText(p, "Range 12"), 0);
  for (int i = 0; i < 500; i++) CHECK_EQ(radarParserFeed(p, '9'), false);
  CHECK_EQ(feedText(p, "\n"), 0);
  CHECK_EQ(p.distanceCm, -1);
  CHECK(!p.present);

  CHECK_EQ(feedText(p, "Range 8\n"), 1);
  CHECK_EQ(p.distanceCm, 8);
}

void testLongestLineFits() {
  RadarParser p;
  radarParserInit(p);
  char line[RADAR_LINE_MAX + 1];
  memset(line, ' ', sizeof(line));
  memcpy(line, "Range 5", 7);
  line[RADAR_LINE_MAX - 1] = '\n';
  line[RADAR_LINE_MAX] = 0;
  CHECK_EQ(feedText(p, line), 1);
  CHECK_EQ(p.distanceCm, 5);
}

void testBinaryDistanceOutOfRangeIsUnknown() {
  RadarParser p;
  radarParserInit(p);
  const uint8_t frame[] = {0xF4, 0xF3, 0xF2, 0xF1, 0x03, 0x00, 0x01, 0xFF, 0xFF, 0xF8, 0xF7, 0xF6, 0xF5};
  CHECK_EQ(feed(p, frame, sizeof(frame)), 1);
  CHECK(p.present);
  CHECK_EQ(p.distanceCm, -1);
}

void testTextAndFramesMix() {
  RadarParser p;
  radarParserInit(p);
  feedText(p, "O");                     // khung chen vào giữa dòng đang dở
  CHECK_EQ(feed(p, VALID_FRAME, sizeof(VALID_FRAME)), 1);
  CHECK_EQ(feedText(p, "OFF\n"), 1);
  CHECK(!p.present);
  CHECK_EQ(p.distanceCm, -1);
}

}  // namespace

int main() {
  testTextLines();
  testResultOnlyAtEndOfLine();
  testBadTextLinesChangeNothing();
  testBinaryFrame();
  testBinaryFrameWithExtraPayload();
  testLargestAllowedFrameFits();
  testWrongFooterDropped();
  testFrameTooShortForPayload();
  testAbsurdLengthStaysInBuffer();
  testCutFrameDoesNotSwallowNextFrame();
  testGarbageBetweenLines();
  testPrintableGarbageLineOnlyCostsThatLine();
  testVeryLongLine();
  testLongestLineFits();
  testBinaryDistanceOutOfRangeIsUnknown();
  testTextAndFramesMix();
  return CHECK_DONE("test_radar");
}
