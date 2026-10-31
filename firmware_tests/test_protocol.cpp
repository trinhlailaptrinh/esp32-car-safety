// Test mã hoá giao thức: mọi khung đối chiếu từng byte với protocol/golden.txt (sinh theo bảng
// trong docs/GIAO_THUC_BLE.md, không sinh từ bộ mã hoá này). scripts/test_firmware.sh chạy từ gốc repo.
#include <cmath>
#include <cstring>
#include <fstream>
#include <limits>
#include <map>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "protocol.h"

namespace {

using Bytes = std::vector<uint8_t>;
using Fields = std::map<std::string, std::string>;

struct FlagName {
  const char* name;
  bool StatusFrame::*member;
};

const FlagName FLAGS[] = {
    {"parked", &StatusFrame::parked},
    {"silenced", &StatusFrame::silenced},
    {"gasValid", &StatusFrame::gasValid},
    {"present", &StatusFrame::present},
    {"gasOn", &StatusFrame::gasOn},
    {"radarOn", &StatusFrame::radarOn},
    {"gasFault", &StatusFrame::gasFault},
    {"radarSilent", &StatusFrame::radarSilent},
    {"placeHome", &StatusFrame::placeHome},
    {"autoParkOn", &StatusFrame::autoParkOn},
    {"needsCalibration", &StatusFrame::needsCalibration},
    {"personAlarm", &StatusFrame::personAlarm},
    {"autoParked", &StatusFrame::autoParked},
    {"calibrating", &StatusFrame::calibrating},
};
const size_t FLAG_COUNT = sizeof(FLAGS) / sizeof(FLAGS[0]);

struct GoldenStatus {
  std::string line;
  Bytes hex;
  StatusFrame frame;
};

struct GoldenLog {
  std::string line;
  Bytes hex;
  uint16_t bootId;
  std::vector<LogEvent> events;
};

std::vector<GoldenStatus> goldenStatus;
std::vector<GoldenLog> goldenLogs;

Bytes parseHex(const std::string& text) {
  CHECK(text.size() % 2 == 0);
  Bytes out;
  for (size_t i = 0; i + 1 < text.size(); i += 2) {
    out.push_back((uint8_t)std::stoul(text.substr(i, 2), nullptr, 16));
  }
  return out;
}

// Lấy và xoá khoá khỏi dòng: khoá thiếu là hỏng, khoá thừa bị bắt ở finish()
std::string take(Fields& f, const char* key) {
  auto it = f.find(key);
  if (it == f.end()) {
    CHECK(!"golden thieu khoa");
    std::printf("  khoa: %s\n", key);
    return "0";
  }
  std::string value = it->second;
  f.erase(it);
  return value;
}

long long takeNumber(Fields& f, const char* key) {
  return std::stoll(take(f, key));
}

void finish(const Fields& f, const std::string& line) {
  CHECK(f.empty());
  if (!f.empty()) std::printf("  khoa thua o dong: %s\n", line.c_str());
}

void readStatus(Fields& f, const std::string& line) {
  GoldenStatus g{};
  g.line = line;
  g.hex = parseHex(take(f, "hex"));
  CHECK_EQ(takeNumber(f, "version"), PROTOCOL_VERSION);
  g.frame.seq = (uint8_t)takeNumber(f, "seq");
  g.frame.alarm = (AlarmType)takeNumber(f, "alarm");
  g.frame.gasLevel = (GasLevel)takeNumber(f, "gasLevel");
  for (const FlagName& flag : FLAGS) g.frame.*flag.member = takeNumber(f, flag.name) == 1;
  g.frame.coPpm = (float)takeNumber(f, "coPpm");
  g.frame.flammablePpm = (float)takeNumber(f, "flammablePpm");
  g.frame.distanceCm = (int32_t)takeNumber(f, "distanceCm");
  g.frame.ratioX100 = (float)takeNumber(f, "ratioX100");
  g.frame.warmupSec = (uint32_t)takeNumber(f, "warmupSec");
  g.frame.graceSec = (uint32_t)takeNumber(f, "graceSec");
  g.frame.voltMv = (float)takeNumber(f, "voltMv");
  g.frame.uptimeSec = (uint32_t)takeNumber(f, "uptimeSec");
  finish(f, line);
  goldenStatus.push_back(g);
}

void readLog(Fields& f, const std::string& line) {
  GoldenLog g{};
  g.line = line;
  g.hex = parseHex(take(f, "hex"));
  CHECK_EQ(takeNumber(f, "version"), PROTOCOL_VERSION);
  long long count = takeNumber(f, "count");
  g.bootId = (uint16_t)takeNumber(f, "bootId");
  std::stringstream items(take(f, "events"));
  std::string item;
  while (std::getline(items, item, ',')) {
    unsigned long uptime = 0;
    unsigned type = 0, arg = 0, value = 0;
    CHECK_EQ(std::sscanf(item.c_str(), "%lu:%u:%u:%u", &uptime, &type, &arg, &value), 4);
    g.events.push_back({(uint32_t)uptime, (uint8_t)type, (uint8_t)arg, (uint16_t)value});
  }
  CHECK_EQ(g.events.size(), count);
  finish(f, line);
  goldenLogs.push_back(g);
}

bool loadGolden() {
  std::ifstream file("protocol/golden.txt");
  if (!file) {
    std::printf("HONG: khong mo duoc protocol/golden.txt\n");
    checkFailures++;
    return false;
  }
  std::string line;
  while (std::getline(file, line)) {
    if (line.empty() || line[0] == '#') continue;
    std::stringstream words(line);
    std::string kind, word;
    words >> kind;
    Fields fields;
    while (words >> word) {
      size_t eq = word.find('=');
      CHECK(eq != std::string::npos);
      if (eq != std::string::npos) fields[word.substr(0, eq)] = word.substr(eq + 1);
    }
    if (kind == "status") readStatus(fields, line);
    else if (kind == "log") readLog(fields, line);
    else CHECK(!"golden co dong la");
  }
  return true;
}

void checkBytes(const uint8_t* actual, const Bytes& expected, const std::string& line) {
  if (std::memcmp(actual, expected.data(), expected.size()) == 0) {
    CHECK(true);
    return;
  }
  CHECK(!"khung lech golden");
  std::printf("  dong: %s\n", line.c_str());
  for (size_t i = 0; i < expected.size(); i++) {
    if (actual[i] != expected[i]) {
      std::printf("  byte %zu: %02x, mong doi %02x\n", i, actual[i], expected[i]);
    }
  }
}

Bytes encode(const StatusFrame& s) {
  Bytes out(STATUS_FRAME_SIZE);
  protocolEncodeStatus(s, out.data());
  return out;
}

const GoldenStatus* saturatedGolden() {
  for (const GoldenStatus& g : goldenStatus) {
    if (g.frame.coPpm == 65535.0f) return &g;
  }
  return nullptr;
}

// ---------------- khung trạng thái

void testGoldenCoversRequiredCases() {
  CHECK(goldenStatus.size() >= 5);
  CHECK(goldenLogs.size() >= 2);
  bool saturatedCo = false, saturatedFlammable = false, noDistance = false, allFlags = false;
  bool onlyFlag[FLAG_COUNT] = {};
  for (const GoldenStatus& g : goldenStatus) {
    saturatedCo |= g.frame.coPpm == 65535.0f;
    saturatedFlammable |= g.frame.flammablePpm == 65535.0f;
    noDistance |= g.frame.distanceCm == -1;
    size_t on = 0, last = 0;
    for (size_t i = 0; i < FLAG_COUNT; i++) {
      if (g.frame.*FLAGS[i].member) {
        on++;
        last = i;
      }
    }
    if (on == 1) onlyFlag[last] = true;
    allFlags |= on == FLAG_COUNT;
  }
  CHECK(saturatedCo);
  CHECK(saturatedFlammable);
  CHECK(noDistance);
  CHECK(allFlags);
  // Mỗi cờ có một khung bật riêng nó: khung bật hết không bắt được hai bit bị đổi chỗ
  for (size_t i = 0; i < FLAG_COUNT; i++) CHECK(onlyFlag[i]);
}

void testStatusMatchesGoldenByteForByte() {
  for (const GoldenStatus& g : goldenStatus) {
    CHECK_EQ(g.hex.size(), STATUS_FRAME_SIZE);
    if (g.hex.size() != STATUS_FRAME_SIZE) continue;
    uint8_t out[STATUS_FRAME_SIZE];
    protocolEncodeStatus(g.frame, out);
    checkBytes(out, g.hex, g.line);
  }
}

void testStatusSaturatesLikeGoldenFrame() {
  const GoldenStatus* g = saturatedGolden();
  CHECK(g != nullptr);
  if (g == nullptr) return;
  const float inf = std::numeric_limits<float>::infinity();
  for (float big : {65535.4f, 70000.0f, 1.0e9f, inf}) {
    StatusFrame s = g->frame;
    s.coPpm = big;
    s.flammablePpm = big;
    s.ratioX100 = big;
    s.voltMv = big;
    s.warmupSec = 70000;
    s.graceSec = 4294967295UL;
    s.distanceCm = 2000000;   // i16 dương lớn nhất
    Bytes out = encode(s);
    checkBytes(out.data(), g->hex, g->line);
  }
}

void testStatusBadSensorValuesStayInRange() {
  StatusFrame s = {};
  s.coPpm = -5.0f;
  s.flammablePpm = std::numeric_limits<float>::quiet_NaN();
  s.ratioX100 = -std::numeric_limits<float>::infinity();
  s.voltMv = -0.1f;
  s.distanceCm = -32768;      // mọi số âm đều là "không có", không tràn thành số khác
  Bytes out = encode(s);
  for (size_t i = 6; i <= 9; i++) CHECK_EQ(out[i], 0);
  CHECK_EQ(out[10], 0xFF);
  CHECK_EQ(out[11], 0xFF);
  for (size_t i = 12; i <= 13; i++) CHECK_EQ(out[i], 0);
  for (size_t i = 18; i <= 19; i++) CHECK_EQ(out[i], 0);
}

void testStatusRoundsToNearest() {
  StatusFrame s = {};
  s.coPpm = 12.6f;
  s.flammablePpm = 12.4f;
  s.ratioX100 = 65534.6f;
  Bytes out = encode(s);
  CHECK_EQ(out[6], 13);
  CHECK_EQ(out[8], 12);
  CHECK_EQ(out[12] | (out[13] << 8), 65535);
}

// ---------------- lệnh

Engine commandEngine;
int commandCalls;
int calibrateCalls;
int testOutputCalls;

const CommandHandlers ENGINE_HANDLERS = {
    [](bool on) { commandCalls++; engineSetParked(commandEngine, on, 1000); },
    [] { commandCalls++; engineAcknowledge(commandEngine, 1000); },
    [](bool gas, bool on) { commandCalls++; engineSetSensor(commandEngine, gas, on); },
    [] { commandCalls++; calibrateCalls++; },
    [](bool home) { commandCalls++; engineSetPlace(commandEngine, home); },
    [](bool on) { commandCalls++; engineSetAutoPark(commandEngine, on); },
    [] { commandCalls++; testOutputCalls++; },
};

void resetCommandEngine() {
  engineInit(commandEngine, false, true, 0);
  commandCalls = 0;
  calibrateCalls = 0;
  testOutputCalls = 0;
}

bool commandIsValid(uint8_t code, uint8_t param) {
  switch (code) {
    case 1: case 3: case 4: case 6: case 7: return param <= 1;
    case 2: case 5: case 8: return param == 0;
    default: return false;
  }
}

void checkEngineUntouched() {
  CHECK(!commandEngine.parked);
  CHECK(commandEngine.gasEnabled);
  CHECK(commandEngine.radarEnabled);
  CHECK(!commandEngine.placeHome);
  CHECK(commandEngine.autoParkOn);
  CHECK(commandEngine.alarm == ALARM_NONE);
  CHECK_EQ(calibrateCalls, 0);
  CHECK_EQ(testOutputCalls, 0);
}

void testEveryTwoByteCommandAcceptedOnlyPerTable() {
  for (int code = 0; code <= 255; code++) {
    for (int param = 0; param <= 255; param++) {
      uint8_t data[COMMAND_SIZE] = {(uint8_t)code, (uint8_t)param};
      bool valid = commandIsValid(data[0], data[1]);

      Command c = {CMD_TEST_OUTPUTS, 0x7E};
      bool parsed = protocolParseCommand(data, sizeof(data), c);
      if (parsed != valid) {
        CHECK(!"phan loai lenh sai");
        std::printf("  lenh %d %d\n", code, param);
      }
      if (valid) {
        CHECK_EQ(c.code, code);
        CHECK_EQ(c.param, param);
      } else {
        CHECK_EQ(c.code, CMD_TEST_OUTPUTS);   // bị từ chối thì không ghi vào out
        CHECK_EQ(c.param, 0x7E);
      }

      resetCommandEngine();
      CHECK_EQ(protocolHandleCommand(data, sizeof(data), ENGINE_HANDLERS), valid);
      CHECK_EQ(commandCalls, valid ? 1 : 0);
      if (!valid) checkEngineUntouched();
    }
  }
}

void testCommandWrongLengthRejected() {
  const uint8_t data[4] = {CMD_SET_PARKED, 1, 0, 0};
  resetCommandEngine();
  for (size_t len : {(size_t)0, (size_t)1, (size_t)3, (size_t)4}) {
    Command c = {CMD_TEST_OUTPUTS, 9};
    CHECK(!protocolParseCommand(data, len, c));
    CHECK_EQ(c.param, 9);
    CHECK(!protocolHandleCommand(data, len, ENGINE_HANDLERS));
  }
  Command c = {CMD_TEST_OUTPUTS, 9};
  CHECK(!protocolParseCommand(nullptr, COMMAND_SIZE, c));
  CHECK(!protocolHandleCommand(nullptr, COMMAND_SIZE, ENGINE_HANDLERS));
  CHECK_EQ(commandCalls, 0);
  checkEngineUntouched();
}

bool send(uint8_t code, uint8_t param) {
  const uint8_t data[COMMAND_SIZE] = {code, param};
  return protocolHandleCommand(data, sizeof(data), ENGINE_HANDLERS);
}

void testValidCommandsReachTheRightAction() {
  resetCommandEngine();
  CHECK(send(CMD_SET_PARKED, 1));
  CHECK(commandEngine.parked);
  CHECK(send(CMD_SET_PARKED, 0));
  CHECK(!commandEngine.parked);

  CHECK(send(CMD_SET_GAS_SENSOR, 0));
  CHECK(!commandEngine.gasEnabled);
  CHECK(commandEngine.radarEnabled);
  CHECK(send(CMD_SET_GAS_SENSOR, 1));
  CHECK(commandEngine.gasEnabled);

  CHECK(send(CMD_SET_RADAR, 0));
  CHECK(!commandEngine.radarEnabled);
  CHECK(commandEngine.gasEnabled);
  CHECK(send(CMD_SET_RADAR, 1));
  CHECK(commandEngine.radarEnabled);

  CHECK(send(CMD_SET_PLACE, 1));
  CHECK(commandEngine.placeHome);
  CHECK(send(CMD_SET_PLACE, 0));
  CHECK(!commandEngine.placeHome);

  CHECK(send(CMD_SET_AUTO_PARK, 0));
  CHECK(!commandEngine.autoParkOn);
  CHECK(send(CMD_SET_AUTO_PARK, 1));
  CHECK(commandEngine.autoParkOn);

  CHECK(send(CMD_CALIBRATE, 0));
  CHECK_EQ(calibrateCalls, 1);
  CHECK(send(CMD_TEST_OUTPUTS, 0));
  CHECK_EQ(testOutputCalls, 1);
}

void testAcknowledgeCommandClearsPersonAlarm() {
  resetCommandEngine();
  commandEngine.personAlarm = true;
  CHECK(send(CMD_ACKNOWLEDGE, 0));
  CHECK(!commandEngine.personAlarm);
}

// ---------------- nhật ký

void pushAll(EventLog& log, const std::vector<LogEvent>& events) {
  for (const LogEvent& e : events) eventLogPush(log, e);
}

void testLogMatchesGoldenByteForByte() {
  for (const GoldenLog& g : goldenLogs) {
    EventLog log = {};
    pushAll(log, g.events);
    uint8_t out[EVENT_LOG_FRAME_MAX];
    size_t size = protocolEncodeLog(log, g.bootId, out, sizeof(out));
    CHECK_EQ(size, g.hex.size());
    if (size == g.hex.size()) checkBytes(out, g.hex, g.line);
  }
}

void testLogOverflowKeepsNewestSixteenMatchingGolden() {
  const GoldenLog* full = nullptr;
  for (const GoldenLog& g : goldenLogs) {
    if (g.events.size() == EVENT_LOG_CAPACITY) full = &g;
  }
  CHECK(full != nullptr);
  if (full == nullptr) return;
  // Số mục cũ bị đẩy ra quanh các mốc vòng: 1 mục, đủ một vòng, hơn một vòng
  for (uint32_t extra : {1U, 5U, 16U, 17U, 40U}) {
    EventLog log = {};
    for (uint32_t i = 0; i < extra; i++) eventLogPush(log, {i, EVENT_POWER_ON, 0, 0});
    pushAll(log, full->events);
    CHECK_EQ(log.count, EVENT_LOG_CAPACITY);
    uint8_t out[EVENT_LOG_FRAME_MAX];
    CHECK_EQ(protocolEncodeLog(log, full->bootId, out, sizeof(out)), EVENT_LOG_FRAME_MAX);
    checkBytes(out, full->hex, full->line);
  }
}

uint32_t entryUptime(const uint8_t* frame, size_t index) {
  const uint8_t* p = frame + EVENT_LOG_HEADER_SIZE + index * EVENT_LOG_ENTRY_SIZE;
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

void testLogOrderOldestFirstAtEveryFillLevel() {
  EventLog log = {};
  for (uint32_t pushed = 1; pushed <= 50; pushed++) {
    eventLogPush(log, {pushed, EVENT_ALARM_CHANGED, 0, 0});
    uint8_t out[EVENT_LOG_FRAME_MAX];
    size_t expected = pushed < EVENT_LOG_CAPACITY ? pushed : EVENT_LOG_CAPACITY;
    size_t size = protocolEncodeLog(log, 7, out, sizeof(out));
    CHECK_EQ(size, EVENT_LOG_HEADER_SIZE + expected * EVENT_LOG_ENTRY_SIZE);
    CHECK_EQ(out[1], expected);
    for (size_t i = 0; i < expected; i++) {
      CHECK_EQ(entryUptime(out, i), pushed - expected + 1 + i);
    }
  }
}

void testLogEncodeRefusesTooSmallBuffer() {
  EventLog log = {};
  eventLogPush(log, {1, EVENT_POWER_ON, 0, 0});
  const size_t needed = EVENT_LOG_HEADER_SIZE + EVENT_LOG_ENTRY_SIZE;
  uint8_t out[EVENT_LOG_FRAME_MAX];
  std::memset(out, 0xAA, sizeof(out));
  CHECK_EQ(protocolEncodeLog(log, 1, out, needed - 1), 0);
  CHECK_EQ(out[0], 0xAA);             // không ghi dở dang
  CHECK_EQ(protocolEncodeLog(log, 1, nullptr, sizeof(out)), 0);
  CHECK_EQ(protocolEncodeLog(log, 1, out, needed), needed);
}

}  // namespace

int main() {
  if (loadGolden()) {
    testGoldenCoversRequiredCases();
    testStatusMatchesGoldenByteForByte();
    testStatusSaturatesLikeGoldenFrame();
    testLogMatchesGoldenByteForByte();
    testLogOverflowKeepsNewestSixteenMatchingGolden();
  }
  testStatusBadSensorValuesStayInRange();
  testStatusRoundsToNearest();
  testEveryTwoByteCommandAcceptedOnlyPerTable();
  testCommandWrongLengthRejected();
  testValidCommandsReachTheRightAction();
  testAcknowledgeCommandClearsPersonAlarm();
  testLogOrderOldestFirstAtEveryFillLevel();
  testLogEncodeRefusesTooSmallBuffer();
  return CHECK_DONE("test_protocol");
}
