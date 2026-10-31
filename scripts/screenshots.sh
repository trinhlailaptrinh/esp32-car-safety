#!/usr/bin/env bash
# Chụp ảnh màn hình app trên một simulator bằng ScreenshotTests (thanh trạng thái 9:41).
#   bash scripts/screenshots.sh "<tên simulator>" <mã ngôn ngữ, ví dụ vi hoặc en> <thư mục ra>
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE_NAME=${1:?tên simulator}
LANG_CODE=${2:?mã ngôn ngữ}
OUT=${3:?thư mục ra}
case "$LANG_CODE" in
  vi) REGION=VN ;;
  en) REGION=US ;;
  *) REGION=$(echo "$LANG_CODE" | tr '[:lower:]' '[:upper:]') ;;
esac

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for d in devices:
        if d["name"] == name:
            print(d["udid"]); sys.exit()
' "$DEVICE_NAME")
[ -n "$UDID" ] || { echo "Không có simulator tên \"$DEVICE_NAME\" (Xcode → Settings → Components)"; exit 1; }

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl terminate "$UDID" com.apple.Preferences 2>/dev/null || true
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100

mkdir -p "$OUT"
HS=$(mktemp -d)
trap 'kill "${XB:-0}" 2>/dev/null || true; rm -rf "$HS"' EXIT
[ -d App.xcodeproj ] || xcodegen generate --quiet

TEST_RUNNER_SCREENSHOT_DIR="$HS" \
  xcodebuild test -project App.xcodeproj -scheme App -destination "id=$UDID" -collect-test-diagnostics never \
  -only-testing:AppTests/ScreenshotTests -testLanguage "$LANG_CODE" -testRegion "$REGION" \
  > "$HS/xcodebuild.log" 2>&1 &
XB=$!

# Chụp mỗi màn hình test báo sẵn sàng; dừng khi test có kết quả (xcodebuild đôi khi treo sau đó)
while kill -0 "$XB" 2>/dev/null; do
  for ready in "$HS"/*.ready; do
    [ -e "$ready" ] || continue
    name=$(basename "$ready" .ready)
    [ -e "$HS/$name.done" ] && continue
    xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null 2>&1
    echo "đã chụp $name"
    touch "$HS/$name.done"
  done
  grep -qE "Test Suite 'All tests' (passed|failed)|\*\* TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$HS/xcodebuild.log" && break
  sleep 0.3
done
sleep 2
xcrun simctl status_bar "$UDID" clear

if grep -qE "Test Suite 'All tests' passed|\*\* TEST SUCCEEDED" "$HS/xcodebuild.log"; then
  echo "Xong: $(ls "$OUT" | wc -l | tr -d ' ') ảnh trong $OUT"
else
  grep -E "error:|failed" "$HS/xcodebuild.log" | head -20
  exit 1
fi
