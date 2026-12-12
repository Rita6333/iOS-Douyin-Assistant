#!/bin/sh
# 交叉编译 DYins.dylib（不需要 Xcode / iOS SDK）
# 依赖：zig 0.13+（zig cc 自带 clang 前端 + Mach-O 链接器）
set -e
cd "$(dirname "$0")/.."

ZIG=${ZIG:-zig}
OUT=prebuilt/DYins.dylib

mkdir -p prebuilt
"$ZIG" cc \
  -target aarch64-macos \
  -dynamiclib \
  -fno-objc-arc \
  -O2 \
  -I src \
  -Wl,-undefined,dynamic_lookup \
  -Wl,-install_name,@rpath/DYins.dylib \
  -o "$OUT" \
  src/*.m

# 把 LC_BUILD_VERSION 的平台从 macOS(1) 改成 iOS(2)
python3 tools/patch_ios.py "$OUT"
file "$OUT"
