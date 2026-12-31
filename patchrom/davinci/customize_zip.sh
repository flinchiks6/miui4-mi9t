#!/bin/bash
# Fixups on patchrom's out/ZIP before MIUI_davinci.zip is packed (phase P5).
# $1 = ZIP_DIR. Kept deliberately small: everything device-specific lives in
# the AOSP device tree and is already in stockrom.zip.
set -euo pipefail
Z="${1:?usage: customize_zip.sh ZIP_DIR}"
DEV="$(cd "$(dirname "$0")/../.." && pwd)/device/xiaomi/davinci"

# KitKat configs that MIUI's build must not overwrite.
for f in init.davinci.rc ueventd.davinci.rc; do
    [ -f "$DEV/rootdir/$f" ] && install -m 0644 "$DEV/rootdir/$f" "$Z/"
done
for f in audio_policy.conf media_codecs.xml wpa_supplicant.conf; do
    [ -f "$DEV/rootdir/$f" ] || continue
    case "$f" in
        wpa_supplicant.conf) d="$Z/system/etc/wifi" ;;
        *)                   d="$Z/system/etc" ;;
    esac
    mkdir -p "$d" && install -m 0644 "$DEV/rootdir/$f" "$d/$f"
done
echo "customize_zip.sh: davinci fixups done"
