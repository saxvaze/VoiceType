#!/bin/bash
# Builds VoiceType in Release and packages it as dist/VoiceType.dmg
# (VoiceType.app plus an Applications shortcut to drag it onto).
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build
command -v xcodegen >/dev/null && xcodegen generate --quiet

xcodebuild build \
  -scheme VoiceType \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  > build/release.log 2>&1 || { tail -30 build/release.log; echo "Build failed, full log: build/release.log"; exit 1; }

app="build/DerivedData/Build/Products/Release/VoiceType.app"
codesign --verify --deep --strict "$app"

stage="build/dmg"
rm -rf "$stage" && mkdir -p "$stage" dist
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"

rm -f dist/VoiceType.dmg
hdiutil create -volname "VoiceType" -srcfolder "$stage" -fs HFS+ -format UDZO -ov dist/VoiceType.dmg >/dev/null
rm -rf "$stage"
echo "Created $(pwd)/dist/VoiceType.dmg"
