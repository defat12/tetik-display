#!/bin/bash
# Tetik Display ses sürücüsünü derler: build/TetikAudio.driver
# Builds the Tetik Display audio driver into build/TetikAudio.driver
set -euo pipefail
cd "$(dirname "$0")"

OUT=build/TetikAudio.driver
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS"
cp Info.plist "$OUT/Contents/Info.plist"

clang -bundle -O2 -Wall -Wextra -Wno-unused-parameter \
  -arch arm64 -arch x86_64 \
  -mmacosx-version-min=12.0 \
  -framework CoreAudio -framework CoreFoundation \
  -o "$OUT/Contents/MacOS/TetikAudio" TetikAudio.c

# coreaudiod imzasız eklentiyi yüklemez; ad-hoc imza yeterli.
codesign --force --sign - "$OUT"
echo "Hazır / Built: $PWD/$OUT"
