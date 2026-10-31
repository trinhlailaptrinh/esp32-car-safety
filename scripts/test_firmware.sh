#!/usr/bin/env bash
# Kiểm firmware không cần mạch thật: test logic trên máy Mac, rồi biên dịch cho ESP32.
#   bash scripts/test_firmware.sh          test logic + biên dịch
#   bash scripts/test_firmware.sh --logic  chỉ test logic (nhanh)
# Mỗi tệp firmware_tests/test_*.cpp là một chương trình test, dịch cùng các tệp logic thuần trong CarSafety/.
# Tệp logic thuần là tệp không include Arduino.h: thêm tên vào LOGIC_SOURCES khi tạo tệp mới.
set -euo pipefail
cd "$(dirname "$0")/.."
LOGIC_SOURCES=()
[ -f firmware_tests/sources.txt ] && while read -r f; do [ -n "$f" ] && LOGIC_SOURCES+=("$f"); done < firmware_tests/sources.txt
mkdir -p firmware_tests/bin
ran=0
for t in firmware_tests/test_*.cpp; do
  [ -e "$t" ] || continue
  bin="firmware_tests/bin/$(basename "${t%.cpp}")"
  c++ -std=c++17 -Wall -Wextra -Werror -DHOST_TEST -ICarSafety -Ifirmware_tests "$t" ${LOGIC_SOURCES[@]+"${LOGIC_SOURCES[@]}"} -o "$bin"
  "$bin"
  ran=$((ran + 1))
done
echo "Test logic: $ran chương trình đạt"
[ "${1:-}" = "--logic" ] && exit 0
PIO=${PIO:-$HOME/.platformio/penv/bin/pio}
"$PIO" run -e esp32dev -e web 2>&1 | grep -E '^(RAM|Flash):|error|Error|SUCCESS|FAILED'
test "${PIPESTATUS[0]}" -eq 0
# Tên WiFi là chuỗi chỉ web.cpp dùng: bản mặc định không được chứa nó, bản web phải có
SSID=$(sed -n 's/^#define WIFI_AP_SSID *"\(.*\)".*/\1/p' CarSafety/config.h)
if grep -q "$SSID" .pio/build/esp32dev/firmware.bin; then
  echo "HONG: bản mặc định vẫn có WiFi"
  exit 1
fi
grep -q "$SSID" .pio/build/web/firmware.bin || { echo "HONG: bản web không có WiFi"; exit 1; }
echo "WiFi: bản mặc định tắt, bản web bật"
