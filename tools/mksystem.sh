#!/bin/bash
# Build stockrom.zip for MiCode patchrom (phase P5).
#
# patchrom's "make zip" expects a flashable-looking zip of our own deodexed
# AOSP 4.4.4 /system: system/ at the root, plus META-INF and build.prop. It is
# the *input* to the smali merge, not the ROM we flash (see patchrom/davinci/).
#
#   KK_AOSP_OUT=/srv/aosp/out/target/product/davinci ./tools/mksystem.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
O="${KK_AOSP_OUT:-$HERE/out/aosp/target/product/davinci}"
OUT="$HERE/out/miui"
[ -d "$O/system" ] || { echo "no $O/system" >&2; exit 1; }
mkdir -p "$OUT"
rm -f "$OUT/stockrom.zip"
(cd "$O" && zip -q -r -y "$OUT/stockrom.zip" system)
echo "$OUT/stockrom.zip: $(stat -c %s "$OUT/stockrom.zip") bytes"
echo "Next: copy it to the patchrom workspace as stockrom.zip and run"
echo "      make -f patchrom/davinci/makefile zip  (see patchrom/davinci/README.md)"
