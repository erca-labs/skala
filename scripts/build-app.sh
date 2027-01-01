#!/usr/bin/env bash
# Builds dist/Skala.app for this Mac.
#   --dmg   builds dist/Skala.dmg to share, for both Apple silicon and Intel
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Skala"
DIST_DIR="$ROOT_DIR/dist"
SHARE=false
if [[ "${1:-}" == --dmg ]]; then SHARE=true; DIST_DIR="$DIST_DIR/share"; fi
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

cd "$ROOT_DIR"
echo "Building $APP_NAME (release)..."
if $SHARE; then
  BINARIES=()
  for arch in arm64 x86_64; do
    build=(swift build -c release --product "$APP_NAME" --triple "$arch-apple-macosx14.0")
    "${build[@]}"
    BINARIES+=("$("${build[@]}" --show-bin-path)/$APP_NAME")
  done
else
  build=(swift build -c release --product "$APP_NAME")
  "${build[@]}"
  BINARIES=("$("${build[@]}" --show-bin-path)/$APP_NAME")
fi

echo "Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
if $SHARE; then rm -rf "$DIST_DIR"; fi
mkdir -p "$MACOS" "$RESOURCES"

lipo -create "${BINARIES[@]}" -output "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Skala.icns" "$ROOT_DIR/Resources/Assets.car" "$RESOURCES/"

cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Skala</string>
    <key>CFBundleIdentifier</key>
    <string>dev.erca.skala</string>
    <key>CFBundleIconFile</key>
    <string>Skala</string>
    <key>CFBundleIconName</key>
    <string>Skala</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Skala</string>
    <key>CFBundleDisplayName</key>
    <string>Skala</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License © 2026 ercadev</string>
</dict>
</plist>
EOF

cat > "$CONTENTS/PkgInfo" << 'EOF'
APPL????
EOF

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

codesign --verify --deep --strict "$APP_BUNDLE"

if $SHARE; then
  lipo "$MACOS/$APP_NAME" -verify_arch arm64 x86_64
  ln -s /Applications "$DIST_DIR/Applications"
  hdiutil create -quiet -ov -volname "$APP_NAME" -srcfolder "$DIST_DIR" -format UDZO "$ROOT_DIR/dist/$APP_NAME.dmg"
  rm -rf "$DIST_DIR"
  echo "Done: $ROOT_DIR/dist/$APP_NAME.dmg"
else
  echo "Done: $APP_BUNDLE"
fi
