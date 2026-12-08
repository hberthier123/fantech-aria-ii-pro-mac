#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product AriaControl
bin="$(swift build -c release --show-bin-path)/AriaControl"
app="dist/Aria Control.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin" "$app/Contents/MacOS/AriaControl"
cp assets/Info.plist "$app/Contents/Info.plist"
icons="$(mktemp -d)/Aria.iconset"
mkdir -p "$icons"
trap 'rm -r "$(dirname "$icons")"' EXIT
for size in 16 32 128 256 512; do
    sips -s format png -z "$size" "$size" assets/icon.svg --out "$icons/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -s format png -z "$double" "$double" assets/icon.svg --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Aria.icns"
codesign --force --sign "${ARIA_SIGNING_IDENTITY:--}" --identifier local.aria-control.app "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
