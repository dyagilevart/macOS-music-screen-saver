#!/bin/bash
# Builds build/YandexMusic.saver. Does not change xcode-select.
set -euo pipefail
cd "$(dirname "$0")"

XCODE_DEV="/Applications/Xcode.app/Contents/Developer"
if [[ ! -x "$XCODE_DEV/usr/bin/xcodebuild" ]]; then
  echo "Нужен полный Xcode.app (xcodebuild). Сейчас активны только Command Line Tools." >&2
  exit 1
fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-$XCODE_DEV}"

xcodebuild \
  -project YandexMusicSaver.xcodeproj \
  -scheme YandexMusicSaver \
  -configuration Release \
  CODE_SIGNING_ALLOWED=NO \
  build

IDENTITY="$(security find-identity -p codesigning -v | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --sign "$IDENTITY" --timestamp=none "build/YandexMusic.saver"
else
  codesign --force --sign - --timestamp=none "build/YandexMusic.saver"
fi
echo "Built build/YandexMusic.saver"
