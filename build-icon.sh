#!/bin/zsh
set -eu
cd "${0:A:h}"
ICONSET="$PWD/.build/USB3Viewer.iconset"
mkdir -p "$ICONSET" Assets
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/USB3Viewer.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Assets/USB3Viewer.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o Assets/USB3Viewer.icns
