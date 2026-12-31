#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$ROOT/app"
BUILD_APP="$ROOT/build/DamDam.app"

if [ ! -f "$ROOT/tinyasr/target/release/libtinyasr.a" ]; then
  echo "Building tinyasr static library..."
  if [ ! -d "$ROOT/tinyasr/.git" ]; then
    rm -rf "$ROOT/tinyasr"
    git clone --depth 1 https://github.com/dkaraush/tinyasr.git "$ROOT/tinyasr"
  fi
  (cd "$ROOT/tinyasr" && cargo build --release --features c-api)
fi

pkill -9 -x DamDam || true

rm -rf "$BUILD_APP"
mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources"

cp "$APP_SRC/Info.plist" "$BUILD_APP/Contents/Info.plist"
cp "$ROOT/assets/AppIcon.icns" "$BUILD_APP/Contents/Resources/AppIcon.icns"

swiftc -O -target arm64-apple-macos14.0 \
  -I "$ROOT/tinyasr/include" \
  -import-objc-header "$APP_SRC/DamDam-Bridging-Header.h" \
  "$APP_SRC"/*.swift \
  "$ROOT/tinyasr/target/release/libtinyasr.a" \
  -framework AppKit -framework AVFoundation -framework SwiftUI -framework Carbon -framework ApplicationServices \
  -lc++ -o "$BUILD_APP/Contents/MacOS/DamDam"

codesign --force --deep --options runtime --entitlements "$APP_SRC/entitlements.plist" --sign - "$BUILD_APP"
codesign --verify --deep --strict "$BUILD_APP"

rm -rf /Applications/DamDam.app
cp -R "$BUILD_APP" /Applications/DamDam.app

open -a /Applications/DamDam.app
sleep 1
pgrep -fl DamDam
