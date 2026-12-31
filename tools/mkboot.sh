#!/bin/bash
# Pack out/boot/kk-davinci.img for the native KitKat boot on davinci (phase P2).
#
#   boot.img header v1, stock Image.gz-dtb kernel, our gzip newc cpio ramdisk:
#     /init           kkshim (arm64 static, built by tools/build-native.sh)
#     /init.kk        AOSP 4.4.4 init (arm, 32-bit)
#     /system/...     optional: put small systems in the ramdisk, real ones in
#                     the "kksystem" ext4 image in the super tail (see PLAN.md)
#
# Test ONLY with `fastboot boot out/boot/kk-davinci.img`. Never flash it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$HERE/out/boot"
R="$OUT/ramdisk"
DEV="$HERE/device/xiaomi/davinci"

# Inputs (all local, none of them committed to git; see BLOBS.md).
KK_KERNEL="${KK_KERNEL:-$HERE/stock/boot/kernel}"
KK_NATIVE="${KK_NATIVE:-$OUT/native}"
KK_AOSP_OUT="${KK_AOSP_OUT:-}"                 # AOSP out/target/product/davinci
KK_MKBOOTFS="${KK_MKBOOTFS:-}"                 # AOSP host mkbootfs, optional
KK_IMG="${KK_IMG:-kk-davinci.img}"
KK_CMDLINE="${KK_CMDLINE:-}"

mkdir -p "$OUT"

# 1. Stage the ramdisk. If KK_AOSP_OUT is given, rebuild the staging from the
#    AOSP build; otherwise reuse (and enrich) the existing staging directory.
if [ -n "$KK_AOSP_OUT" ]; then
    [ -d "$KK_AOSP_OUT/root" ] || { echo "no $KK_AOSP_OUT/root" >&2; exit 1; }
    rm -rf "$R" && mkdir -p "$R"
    cp -a "$KK_AOSP_OUT/root/." "$R/"
    rm -rf "$R/system"
    if [ -d "$KK_AOSP_OUT/system" ]; then
        cp -a "$KK_AOSP_OUT/system" "$R/system"
        # KitKat's boot image has a size limit; keep /system minimal here.
        rm -rf "$R/system/tts" "$R/system/app/VideoEditor."* \
               "$R/system/app/Email."* "$R/system/app/Exchange2."* \
               "$R/system/lib/libvideoeditor"*
    fi
    # init chain: kkshim -> KitKat init
    mv "$R/init" "$R/init.kk"
    [ -L "$R/sbin/ueventd" ] || ln -sf ../init.kk "$R/sbin/ueventd"
    # Links a full build makes (kept for partial builds).
    [ -e "$R/system/bin/sh" ] || ln -sf mksh "$R/system/bin/sh"
    for t in cat chmod chown cp date dd df dmesg getprop setprop kill ln ls \
             lsmod mkdir mount mv netstat ps reboot rm rmdir sleep start stop \
             sync top touch umount uptime watchprops id ifconfig insmod log \
             getevent sendevent route renice ionice printenv md5 vmstat lsof; do
        [ -e "$R/system/bin/$t" ] || ln -sf toolbox "$R/system/bin/$t"
    done
else
    [ -d "$R" ] || { echo "no staged ramdisk at $R (set KK_AOSP_OUT)" >&2; exit 1; }
fi

# RC fixups, idempotent so they also apply to a hand-staged ramdisk.
# AOSP's init.rc imports /init.${ro.hardware}.rc; with
# androidboot.hardware=davinci that already means /init.davinci.rc.
if ! grep -qF 'import /init.${ro.hardware}.rc' "$R/init.rc" && \
   ! grep -qF 'import /init.davinci.rc' "$R/init.rc"; then
    sed -i '1a import /init.davinci.rc' "$R/init.rc"
fi
# healthd is "critical" in stock KitKat: without a battery HAL it would reboot
# into recovery. Disable it so the native scripts can start it later.
if grep -q '^service healthd ' "$R/init.rc"; then
    sed -i "/^service healthd /,/^$/{/critical/d}" "$R/init.rc"
    if ! sed -n "/^service healthd /,/^$/p" "$R/init.rc" | grep -q '^ *disabled'; then
        sed -i '/^service healthd /a\    disabled' "$R/init.rc"
    fi
fi

# 2. Our payload, copied on every run so edits need no full AOSP rebuild.
[ -f "$KK_NATIVE/kkshim" ] || {
    echo "missing $KK_NATIVE/kkshim; run tools/build-native.sh first" >&2; exit 1; }
install -m 0750 "$KK_NATIVE/kkshim" "$R/init"
cp "$DEV/rootdir/init.davinci.rc" "$DEV/rootdir/ueventd.davinci.rc" "$R/"
mkdir -p "$R/kk/modules" "$R/lib/firmware" "$R/sbin"
for t in kkdm kkchroot kklogd; do
    [ -f "$KK_NATIVE/$t" ] && install -m 0750 "$KK_NATIVE/$t" "$R/sbin/$t"
done
for s in "$DEV"/native/*.sh; do
    [ -e "$s" ] || continue
    install -m 0755 "$s" "$R/kk/$(basename "$s")"
done
# Stock kernel modules and firmware, extracted from the phone (BLOBS.md).
[ -d "$HERE/stock/modules" ] && cp -a "$HERE/stock/modules/." "$R/kk/modules/"
[ -d "$HERE/stock/firmware" ] && cp -a "$HERE/stock/firmware/." "$R/lib/firmware/"

# 3. newc cpio. AOSP's mkbootfs applies fs_config owners/modes (patch 0009);
#    mkcpio.py is the standalone fallback for host-side experiments.
if [ -n "$KK_MKBOOTFS" ] && [ -x "$KK_MKBOOTFS" ]; then
    "$KK_MKBOOTFS" "$R" > "$OUT/ramdisk.cpio"
else
    python3 "$HERE/tools/mkcpio.py" "$OUT/ramdisk.cpio" "$R" \
        "init=$KK_NATIVE/kkshim:0750" "sbin/kkdm=$KK_NATIVE/kkdm:0750" \
        "sbin/kkchroot=$KK_NATIVE/kkchroot:0750" \
        "sbin/kklogd=$KK_NATIVE/kklogd:0750"
fi
gzip -9 -n -c "$OUT/ramdisk.cpio" > "$OUT/ramdisk.gz"

# 4. boot image v1 with the stock kernel and the stock header values.
[ -f "$KK_KERNEL" ] || {
    echo "missing kernel: $KK_KERNEL (unpack the stock boot.img, see BLOBS.md)" >&2; exit 1; }
CMDLINE="console=ttyMSM0,115200n8 earlycon=msm_geni_serial,0x880000 \
androidboot.hardware=davinci androidboot.console=ttyMSM0 androidboot.memcg=1 \
lpm_levels.sleep_disabled=1 msm_rtb.filter=0x237 service_locator.enable=1 \
swiotlb=1 androidboot.usbcontroller=a600000.dwc3 \
firmware_class.path=/vendor/firmware_mnt/image loop.max_part=7 \
cgroup.memory=nokmem,nosocket androidboot.selinux=permissive \
printk.devkmsg=on log_buf_len=8M $KK_CMDLINE"
python3 "$HERE/tools/mkbootimg.py" \
    --header_version 1 \
    --kernel "$KK_KERNEL" \
    --ramdisk "$OUT/ramdisk.gz" \
    --base 0x00000000 \
    --pagesize 4096 \
    --ramdisk_offset 0x01000000 \
    --tags_offset 0x00000100 \
    --cmdline "$CMDLINE" \
    --output "$OUT/$KK_IMG"

SZ=$(stat -c %s "$OUT/$KK_IMG")
echo "$OUT/$KK_IMG: $SZ bytes"
if [ "$SZ" -gt 134217728 ]; then
    echo "WARNING: boot partition is 134217728 bytes; use the super tail for /system" >&2
fi
echo "Test with: fastboot boot $OUT/$KK_IMG"
