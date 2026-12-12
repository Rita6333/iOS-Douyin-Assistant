#!/usr/bin/env bash
# 无 Theos / 无 Xcode 也能编：zig 自带 clang，交叉产出 arm64 Mach-O dylib，
# 再把 LC_BUILD_VERSION 的 platform 从 macOS(1) 改成 iOS(2)。
set -e
cd "$(dirname "$0")"

ZIG="${ZIG:-/tmp/zig-linux-x86_64-0.13.0/zig}"
if [ ! -x "$ZIG" ]; then
  echo "找不到 zig，先装：https://ziglang.org/download/0.13.0/zig-linux-x86_64-0.13.0.tar.xz"
  echo "解压后 export ZIG=/path/to/zig"
  exit 1
fi

mkdir -p build
$ZIG cc -target aarch64-macos \
  -dynamiclib -undefined dynamic_lookup \
  -fobjc-arc -fblocks -O1 \
  -install_name @rpath/AutoMessagePlugin.dylib \
  -o build/AutoMessagePlugin.dylib \
  src/*.m

python3 tools/patch_platform.py build/AutoMessagePlugin.dylib

echo "== 产物 =="
file build/AutoMessagePlugin.dylib
python3 tools/inspect.py build/AutoMessagePlugin.dylib
