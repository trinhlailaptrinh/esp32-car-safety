#!/usr/bin/env bash
# Chụp trọn bộ ảnh App Store vào fastlane/screenshots/<ngôn ngữ>/ (quy ước của fastlane deliver), Xưởng App gọi
# từ nút "Chụp lại ảnh" trong tab Phát hành (ADR 0028). Mặc định iPhone 6,9" và iPad 13", tiếng Việt và tiếng Anh.
#   bash scripts/store_screenshots.sh
#   LANGS="vi" IPAD= bash scripts/store_screenshots.sh   # chỉ tiếng Việt, bỏ iPad
set -euo pipefail
cd "$(dirname "$0")/.."
LANGS=${LANGS:-"vi en"}
IPHONE=${IPHONE-"iPhone 17 Pro Max"}
IPAD=${IPAD-"iPad Pro 13-inch (M4)"}
xcodegen generate --quiet

pick() {  # simulator đúng tên, không có thì máy cùng loại mới nhất (tên đổi theo từng bản Xcode)
  xcrun simctl list devices available -j | python3 -c '
import json, sys
want, kind = sys.argv[1], sys.argv[2]
names = [d["name"] for v in json.load(sys.stdin)["devices"].values() for d in v]
if want in names: print(want); sys.exit()
alt = sorted(n for n in names if n.startswith(kind) and ("Pro Max" in n if kind == "iPhone" else "13-inch" in n))
print(alt[-1] if alt else "")' "$1" "$2"
}

for lang in $LANGS; do
  locale=$([ "$lang" = en ] && echo en-US || echo "$lang")
  dest="fastlane/screenshots/$locale"
  rm -rf "$dest" && mkdir -p "$dest"
  for kind in iPhone iPad; do
    want=$([ "$kind" = iPhone ] && echo "$IPHONE" || echo "$IPAD")
    [ -n "$want" ] || continue
    device=$(pick "$want" "$kind")
    [ -n "$device" ] || { echo "Không có simulator $kind phù hợp"; exit 1; }
    tmp=$(mktemp -d)
    # Lần đầu trên simulator mới đôi khi chậm: thử lại một lần
    bash scripts/screenshots.sh "$device" "$lang" "$tmp" || bash scripts/screenshots.sh "$device" "$lang" "$tmp"
    for f in "$tmp"/[0-9]*_*.png; do
      [ -e "$f" ] && mv "$f" "$dest/${kind}_$(basename "$f")"
    done
    rm -rf "$tmp"
  done
done
echo "Ảnh trong fastlane/screenshots: $(find fastlane/screenshots -name '*.png' | wc -l | tr -d ' ')"
