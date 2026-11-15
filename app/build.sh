#!/bin/zsh
# Build the optional Brighty app (menu bar item and notifications) into app/build/Brighty.app.
# Requires Xcode or the Command Line Tools (swiftc, iconutil, sips, codesign).
set -euo pipefail

HERE=${0:A:h}
BUILD="$HERE/build"
APP="$BUILD/Brighty.app"
PYTHON=${PYTHON:-/opt/homebrew/bin/python3}

rm -rf "$APP" "$BUILD/AppIcon.iconset"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD/AppIcon.iconset"

"$PYTHON" "$HERE/make_icon.py" "$BUILD/icon-1024.png"
for size in 16 32 128 256 512; do
  sips -z $size $size "$BUILD/icon-1024.png" --out "$BUILD/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$BUILD/icon-1024.png" --out "$BUILD/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cp "$HERE/Info.plist" "$APP/Contents/Info.plist"
swiftc -O -o "$APP/Contents/MacOS/Brighty" "$HERE/Brighty.swift"
codesign --force --sign - "$APP"
echo "Built $APP"
