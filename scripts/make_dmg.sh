#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="$ROOT/build/DamDam.app"
DIST_DIR="$ROOT/dist"
VERSION=$(defaults read "$ROOT/app/Info.plist" CFBundleShortVersionString)
DMG_NAME="DamDam-${VERSION}-arm64.dmg"
OUT_DMG="$DIST_DIR/$DMG_NAME"
STAGE_DIR="/tmp/damdam_dmg_stage_$$"

if [ ! -d "$APP_PATH" ]; then
  echo "build/DamDam.app not found. Run ./build.sh first."
  exit 1
fi

codesign --verify --deep --strict "$APP_PATH"

mkdir -p "$DIST_DIR"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"

cp -R "$APP_PATH" "$STAGE_DIR/DamDam.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/INSTALL.txt" <<'EOF'
DamDam (دَمدَم) — macOS Installation & Gatekeeper Guide
=======================================================

1. Drag DamDam.app into the Applications folder.

2. If macOS says "Apple could not verify DamDam is free of malware" or
   "DamDam is damaged and can't be opened":
   Do NOT worry — DamDam is 100% open-source and NOT malware.
   macOS shows this warning for any downloaded app that isn't notarized
   with a paid Apple Developer ID ($99/year).

   Fix (choose one):
   • Option A (Fastest — Terminal):
     xattr -cr /Applications/DamDam.app

   • Option B (System Settings — no Terminal):
     Open System Settings -> Privacy & Security -> scroll down -> click "Open Anyway".

   • Option C (Homebrew — automatic, no warning):
     brew install --cask guetaquant-byte/tap/damdam

3. Open DamDam from Applications.
   On first launch, DamDam automatically downloads the ~38 MB offline Persian speech model
   (one-time, stored locally in ~/Library/Application Support/DamDam/models).

---
راهنمای نصب فارسی و رفع هشدار امنیتی مک (Gatekeeper):

۱. فایل DamDam.app را داخل پوشه Applications بکشید.

۲. اگر مک پیام داد "Apple could not verify DamDam is free of malware":
   نگران نباشید؛ دَمدَم ۱۰۰٪ متن‌باز و امن است و این پیام فقط به دلیل نداشتن
   امضای پولی اپل (سالی ۹۹ دلار) روی تمام اپ‌های دانلودشده متن‌باز نمایش داده می‌شود.

   راه‌حل (یکی را انتخاب کنید):
   • روش ۱ (سریع‌ترین — ترمینال):
     xattr -cr /Applications/DamDam.app

   • روش ۲ (بدون ترمینال):
     به System Settings -> Privacy & Security بروید و دکمه "Open Anyway" را بزنید.

   • روش ۳ (Homebrew — کاملاً خودکار):
     brew install --cask guetaquant-byte/tap/damdam

۳. برنامه را باز کنید. در اولین اجرا مدل آفلاین فارسی (~۳۸ مگابایت) خودکار دانلود می‌شود.
EOF

rm -f "$OUT_DMG" "$OUT_DMG.sha256"
hdiutil create -volname "DamDam ${VERSION}" -srcfolder "$STAGE_DIR" -ov -format UDZO "$OUT_DMG" >/dev/null
rm -rf "$STAGE_DIR"

(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")
ls -lh "$OUT_DMG" "${OUT_DMG}.sha256"
cat "${OUT_DMG}.sha256"
