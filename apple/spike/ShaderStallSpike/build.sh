#!/bin/sh
set -e
cd "$(dirname "$0")"
SDK=$(xcrun --sdk macosx --show-sdk-path)
clang -fobjc-arc -O2 -isysroot "$SDK" \
  -framework Foundation -framework QuartzCore -framework Metal -framework AppKit \
  -o ShaderStallSpike main.m
echo "built: $(pwd)/ShaderStallSpike"
