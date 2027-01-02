#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="RitalAI"
VERSION="1.0.0"
if [[ -f "$ROOT_DIR/VERSION" ]]; then
  VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
fi
VERSION_CORE="${VERSION%%-*}"
VERSION_CORE="${VERSION_CORE%%+*}"
IFS='.' read -r V_MAJOR V_MINOR V_PATCH _ <<< "$VERSION_CORE"
V_MAJOR="${V_MAJOR:-0}"
V_MINOR="${V_MINOR:-0}"
V_PATCH="${V_PATCH:-0}"
V_MAJOR=$((10#${V_MAJOR//[^0-9]/0}))
V_MINOR=$((10#${V_MINOR//[^0-9]/0}))
V_PATCH=$((10#${V_PATCH//[^0-9]/0}))
BUNDLE_VERSION="$((V_MAJOR * 10000 + V_MINOR * 100 + V_PATCH))"
NO_INSTALL=false
if [[ "${1:-}" == "--no-install" ]]; then
  NO_INSTALL=true
fi
BIN_PRODUCT_NAME="RitalAI"
# A test build overrides this to run beside the installed app.
BUNDLE_ID="${BUNDLE_ID:-com.ritalai.macos}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICONSET_DIR="$BUILD_DIR/${APP_NAME}.iconset"

"$ROOT_DIR/scripts/build_macos_core.sh"

echo "1. Building release binary (attempting Universal arm64 + x86_64)..."
BIN_PATH=""
if swift build -c release --arch arm64 --arch x86_64; then
  UNIVERSAL_BIN="$ROOT_DIR/.build/apple/Products/Release/${BIN_PRODUCT_NAME}"
  if [[ -f "$UNIVERSAL_BIN" ]]; then
    BIN_PATH="$UNIVERSAL_BIN"
  fi
else
  echo "Universal build failed; falling back to native architecture..."
  swift build -c release
fi

if [[ -z "$BIN_PATH" ]]; then
  BIN_PATH="$(swift build -c release --show-bin-path)/${BIN_PRODUCT_NAME}"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "2. Generating AppIcon.icns..."
rm -rf "$ICONSET_DIR" "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
python3 "$ROOT_DIR/scripts/generate_icons.py" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "3. Copying binary and writing Info.plist..."
cp "$BIN_PATH" "$MACOS_DIR/${APP_NAME}"
chmod +x "$MACOS_DIR/${APP_NAME}"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ar</string>
    <key>CFBundleExecutable</key>
    <string>RitalAI</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>RitalAI</string>
    <key>CFBundleDisplayName</key>
    <string>RitalAI</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUNDLE_VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAccessibilityUsageDescription</key>
    <string>RitalAI needs Accessibility access to read selected text and replace it directly in other apps.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>RitalAI needs Screen Recording access for Circle to Search visual screen analysis.</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Translate with RitalAI</string>
            </dict>
            <key>NSMessage</key>
            <string>translateSelectionFromService</string>
            <key>NSPortName</key>
            <string>RitalAI</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSStringPboardType</string>
                <string>public.utf8-plain-text</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

echo "4. Ad-hoc signing ${APP_NAME}.app..."
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"

if [[ "$NO_INSTALL" == "true" ]]; then
  echo "Skipping installation to /Applications (--no-install). Bundle ready at: $APP_BUNDLE"
else
  INSTALL_APP="/Applications/${APP_NAME}.app"
  echo "5. Installing to ${INSTALL_APP}..."
  rm -rf "$INSTALL_APP"
  ditto "$APP_BUNDLE" "$INSTALL_APP"
  codesign --verify --deep --strict "$INSTALL_APP"
  echo "Built and installed successfully: $INSTALL_APP"
fi
