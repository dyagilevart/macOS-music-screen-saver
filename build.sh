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

codesign --force --sign - --timestamp=none "build/YandexMusic.saver"
echo "Built build/YandexMusic.saver"
