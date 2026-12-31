#!/bin/bash
# Build the static arm64 helpers in device/xiaomi/davinci/shim with the NDK.
#   kkshim -> /init of our ramdisk (first-stage shim)
#   kkdm, kkchroot, kklogd -> /sbin (used by the KitKat-side scripts)
#
#   NDK_DIR=/path/to/ndk/.../toolchains/llvm/prebuilt/linux-x86_64/bin \
#       ./tools/build-native.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
S="$HERE/device/xiaomi/davinci/shim"
B="$HERE/out/boot/native"
NDK_DIR="${NDK_DIR:-$HOME/Android/Sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin}"
CC="$NDK_DIR/aarch64-linux-android24-clang"

[ -x "$CC" ] || { echo "no clang at $CC; set NDK_DIR" >&2; exit 1; }
mkdir -p "$B"
for t in kkshim kkdm kkchroot kklogd; do
    "$CC" -O2 -static -s -Wall -Wno-unused-result -I"$S" -o "$B/$t" "$S/$t.c"
done
ls -la "$B"
echo "Host-side syntax check (no NDK needed):"
for t in kkshim kkdm kkchroot kklogd; do
    gcc -fsyntax-only -Wall -Wno-unused-result "$S/$t.c"
done
