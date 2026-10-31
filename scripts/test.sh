#!/usr/bin/env bash
# Chạy test trên một simulator iPhone có sẵn trong máy. Thêm tham số xcodebuild nếu cần, ví dụ:
#   bash scripts/test.sh -only-testing:AppTests/AppTests
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d App.xcodeproj ] || xcodegen generate --quiet
# Xưởng App cấp simulator riêng cho mỗi lượt agent (ADR 0048): dùng máy đó nếu có
DEST=${XUONG_SIMULATOR_UDID:-$(xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
ids = [x["udid"] for k, v in sorted(d.items()) if "iOS" in k for x in v if x["name"].startswith("iPhone")]
print(ids[-1] if ids else "")')}
[ -n "$DEST" ] || { echo "Máy không có simulator iPhone nào (Xcode → Settings → Components)"; exit 1; }
# Không dùng -quiet: giữ dòng "Test Case ... passed/failed" và "Executed N tests" làm bằng chứng cho Reviewer AI,
# lọc bớt phần còn lại. pipefail giữ mã thoát của xcodebuild
xcodebuild test -project App.xcodeproj -scheme App -destination "id=$DEST" "$@" 2>&1 |
  awk '/^Test (Suite|Case)|Executed [0-9]+ test|error:|\*\* TEST|xcodebuild: error/'
