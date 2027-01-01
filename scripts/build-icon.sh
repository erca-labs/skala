#!/usr/bin/env bash
# Compiles Resources/Skala.icon into the two files the app ships. Needs Xcode 26, and only when the icon changes.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../Resources"
OUT="$(mktemp -d)"
xcrun actool Skala.icon --compile "$OUT" --app-icon Skala --platform macosx --minimum-deployment-target 14.0 \
  --output-partial-info-plist "$OUT/info.plist" --errors --warnings
cp "$OUT/Skala.icns" "$OUT/Assets.car" .
rm -r "$OUT"
