#include "protocol.h"

// Enum của engine đi thẳng ra khung trạng thái: số phải khớp bảng trong tài liệu giao thức.
static_assert(ALARM_NONE == 0 && ALARM_GAS_WARN == 1 && ALARM_PERSON == 2 &&
              ALARM_GAS_DANGER == 3 && ALARM_CRITICAL == 4, "mã alarm lệch giao thức");
static_assert(GAS_OK == 0 && GAS_WARN == 1 && GAS_DANGER == 2, "mã gasLevel lệch giao thức");

static void putU16(uint8_t* p, uint16_t v) {
  p[0] = (uint8_t)(v & 0xFF);
  p[1] = (uint8_t)(v >> 8);
}

static void putU32(uint8_t* p, uint32_t v) {
  putU16(p, (uint16_t)(v & 0xFFFF));
  putU16(p + 2, (uint16_t)(v >> 16));
}

// Số thực sang u16, làm tròn. NaN và số âm thành 0, vô cực và số quá lớn thành 65535.
static uint16_t saturateU16(float v) {
  if (!(v > 0.0f)) return 0;
  if (v >= 65535.0f) return 65535;
  return (uint16_t)(v + 0.5f);
}

static uint16_t saturateU16(uint32_t v) {
  return v > 65535UL ? (uint16_t)65535 : (uint16_t)v;
}

// Mọi giá trị âm đều nghĩa là không có khoảng cách; ngược lại bão hoà ở 32767.
static int16_t encodeDistance(int32_t cm) {
  if (cm < 0) return -1;
  return cm > 32767L ? (int16_t)32767 : (int16_t)cm;
}

static uint8_t packFlags(const bool (&bits)[8]) {
  uint8_t out = 0;
  for (int i = 0; i < 8; i++) {
    if (bits[i]) out |= (uint8_t)(1U << i);
  }
  return out;
}

void protocolEncodeStatus(const StatusFrame& s, uint8_t out[STATUS_FRAME_SIZE]) {
  const bool flagsA[8] = {s.parked, s.silenced, s.gasValid, s.present,
                          s.gasOn, s.radarOn, s.gasFault, s.radarSilent};
  const bool flagsB[8] = {s.placeHome, s.autoParkOn, s.needsCalibration, s.personAlarm,
                          s.autoParked, s.calibrating, false, false};
  out[0] = PROTOCOL_VERSION;
  out[1] = s.seq;
  out[2] = (uint8_t)s.alarm;
  out[3] = (uint8_t)s.gasLevel;
  out[4] = packFlags(flagsA);
  out[5] = packFlags(flagsB);
  putU16(out + 6, saturateU16(s.coPpm));
  putU16(out + 8, saturateU16(s.flammablePpm));
  putU16(out + 10, (uint16_t)encodeDistance(s.distanceCm));
  putU16(out + 12, saturateU16(s.ratioX100));
  putU16(out + 14, saturateU16(s.warmupSec));
  putU16(out + 16, saturateU16(s.graceSec));
  putU16(out + 18, saturateU16(s.voltMv));
  putU32(out + 20, s.uptimeSec);
}

bool protocolParseCommand(const uint8_t* data, size_t len, Command& out) {
  if (data == nullptr || len != COMMAND_SIZE) return false;
  uint8_t code = data[0];
  uint8_t param = data[1];
  switch (code) {
    case CMD_SET_PARKED:
    case CMD_SET_GAS_SENSOR:
    case CMD_SET_RADAR:
    case CMD_SET_PLACE:
    case CMD_SET_AUTO_PARK:
      if (param > 1) return false;
      break;
    case CMD_ACKNOWLEDGE:
    case CMD_CALIBRATE:
    case CMD_TEST_OUTPUTS:
      if (param != 0) return false;
      break;
    default:
      return false;
  }
  out.code = (CommandCode)code;
  out.param = param;
  return true;
}

bool protocolHandleCommand(const uint8_t* data, size_t len, const CommandHandlers& h) {
  Command c;
  if (!protocolParseCommand(data, len, c)) return false;
  bool on = c.param == 1;
  switch (c.code) {
    case CMD_SET_PARKED:     h.setParked(on); break;
    case CMD_ACKNOWLEDGE:    h.acknowledge(); break;
    case CMD_SET_GAS_SENSOR: h.setSensor(true, on); break;
    case CMD_SET_RADAR:      h.setSensor(false, on); break;
    case CMD_CALIBRATE:      h.calibrate(); break;
    case CMD_SET_PLACE:      h.setPlace(on); break;
    case CMD_SET_AUTO_PARK:  h.setAutoPark(on); break;
    case CMD_TEST_OUTPUTS:   h.testOutputs(); break;
  }
  return true;
}

void eventLogPush(EventLog& log, const LogEvent& event) {
  log.items[log.next] = event;
  log.next = (uint8_t)((log.next + 1) % EVENT_LOG_CAPACITY);
  if (log.count < EVENT_LOG_CAPACITY) log.count++;
}

size_t protocolEncodeLog(const EventLog& log, uint16_t bootId, uint8_t* out, size_t cap) {
  size_t size = EVENT_LOG_HEADER_SIZE + log.count * EVENT_LOG_ENTRY_SIZE;
  if (out == nullptr || cap < size) return 0;
  out[0] = PROTOCOL_VERSION;
  out[1] = log.count;
  putU16(out + 2, bootId);
  // Chưa đầy thì next == count nên oldest = 0; đầy thì next chính là mục cũ nhất.
  size_t oldest = (log.next + EVENT_LOG_CAPACITY - log.count) % EVENT_LOG_CAPACITY;
  uint8_t* p = out + EVENT_LOG_HEADER_SIZE;
  for (size_t i = 0; i < log.count; i++) {
    const LogEvent& e = log.items[(oldest + i) % EVENT_LOG_CAPACITY];
    putU32(p, e.uptimeSec);
    p[4] = e.type;
    p[5] = e.arg;
    putU16(p + 6, e.value);
    p += EVENT_LOG_ENTRY_SIZE;
  }
  return size;
}
