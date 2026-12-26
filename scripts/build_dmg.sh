#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="RitalAI"
VERSION="1.0.0"
if [[ -f "$ROOT_DIR/VERSION" ]]; then
  VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
fi
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
STAGING_DIR="$BUILD_DIR/dmg_staging"
DMG_PATH="$BUILD_DIR/${APP_NAME}-${VERSION}.dmg"

if [[ "${1:-}" != "--skip-build" ]]; then
  "$ROOT_DIR/scripts/build_app.sh" --no-install
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: $APP_BUNDLE not found." >&2
  exit 1
fi

echo "Preparing DMG staging directory..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"

ditto "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/ReadMe - اقرأني.txt" <<TXT
RitalAI for macOS — v${VERSION}
==========================

[العربية]
1. اسحب RitalAI.app إلى مجلد Applications للتثبيت.
2. عند الفتح لأول مرة على macOS 15 Sequoia والأحدث (حيث أزالت Apple خيار Right-Click ← Open):
   افتح RitalAI.app أولاً، ثم من إعدادات النظام ← الخصوصية والأمان ← اضغط "الفتح على أي حال" (Open Anyway)،
   أو نفّذ في Terminal: xattr -cr /Applications/RitalAI.app
3. لتفعيل التحديد التلقائي واستبدال النصوص والبحث البصري:
   فعّل صلاحية «إمكانية الوصول» و«تسجيل الشاشة» لـ RitalAI من إعدادات النظام.

[English]
1. Drag RitalAI.app into the Applications folder.
2. First launch on macOS 15 Sequoia+ (Apple removed Right-Click -> Open for ad-hoc apps):
   Try opening RitalAI.app once, then go to System Settings -> Privacy & Security -> click "Open Anyway",
   or run in Terminal: xattr -cr /Applications/RitalAI.app
3. Grant Accessibility and Screen Recording permissions in System Settings
   to enable drag-to-select, text replacement, and Circle to Search.
TXT

echo "Creating compressed DMG: $DMG_PATH..."
for attempt in 1 2 3; do
  if hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"; then
    break
  fi
  if [[ "$attempt" -eq 3 ]]; then
    echo "Error: hdiutil create failed after 3 attempts." >&2
    exit 1
  fi
  echo "hdiutil busy, retrying ($attempt/3)..."
  sleep 2
done

echo "Verifying DMG..."
hdiutil verify "$DMG_PATH"

rm -rf "$STAGING_DIR"
echo "DMG created successfully: $DMG_PATH"
