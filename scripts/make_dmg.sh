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
DamDam (دَمدَم) — macOS Installation
====================================

1. Drag DamDam.app into the Applications folder.
2. Since DamDam is an open-source ad-hoc signed build (without a paid Apple Developer ID),
   if macOS says the app is damaged or from an unidentified developer, run this once in Terminal:

   xattr -cr /Applications/DamDam.app

3. Open DamDam from Applications.
   On first launch, DamDam automatically downloads the ~38 MB offline Persian speech model
   (one-time, stored locally in ~/Library/Application Support/DamDam/models).

---
راهنمای نصب فارسی:
۱. فایل DamDam.app را داخل پوشه Applications بکشید.
۲. اگر مک خطای امنیتی داد، یک بار در Terminal دستور زیر را بزنید:
   xattr -cr /Applications/DamDam.app
۳. برنامه را باز کنید. در اولین اجرا مدل آفلاین فارسی (~۳۸ مگابایت) خودکار دانلود می‌شود.
EOF

rm -f "$OUT_DMG" "$OUT_DMG.sha256"
hdiutil create -volname "DamDam ${VERSION}" -srcfolder "$STAGE_DIR" -ov -format UDZO "$OUT_DMG" >/dev/null
rm -rf "$STAGE_DIR"

(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")
ls -lh "$OUT_DMG" "${OUT_DMG}.sha256"
cat "${OUT_DMG}.sha256"
