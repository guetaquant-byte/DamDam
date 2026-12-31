#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT/app"
OUT_BIN="/tmp/damdam_tests_$$"

if [ ! -f "$ROOT/tinyasr/target/release/libtinyasr.a" ]; then
  echo "Building tinyasr static library for tests..."
  if [ ! -d "$ROOT/tinyasr/.git" ]; then
    rm -rf "$ROOT/tinyasr"
    git clone --depth 1 https://github.com/dkaraush/tinyasr.git "$ROOT/tinyasr"
  fi
  (cd "$ROOT/tinyasr" && cargo build --release --features c-api)
fi

swiftc -O -target arm64-apple-macos14.0 \
  -I "$ROOT/tinyasr/include" \
  -import-objc-header "$APP_SRC/DamDam-Bridging-Header.h" \
  "$APP_SRC/TinyASREngine.swift" \
  "$APP_SRC/PersianTextNormalizer.swift" \
  "$APP_SRC/SoundFeedback.swift" \
  "$APP_SRC/HUDWindow.swift" \
  "$ROOT/tests/DamDamTests.swift" \
  "$ROOT/tinyasr/target/release/libtinyasr.a" \
  -framework AppKit -framework AVFoundation -framework SwiftUI -framework QuartzCore \
  -lc++ -o "$OUT_BIN"

"$OUT_BIN"
rm -f "$OUT_BIN"
