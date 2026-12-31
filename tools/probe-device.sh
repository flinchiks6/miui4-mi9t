#!/bin/bash
# Read-only probe of a real Mi 9T (davinci) over adb. Writes only into
# out/probe/ on the host; does NOT write anything on the phone.
#
#   ./tools/probe-device.sh [adb serial]
#
# Collected data has no personal files: partition names/sizes, kernel cmdline,
# module and firmware lists, getprop, LP metadata of super. Review before
# sharing, and verify device/xiaomi/davinci/shim/davinci_board.h against it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$HERE/out/probe"
mkdir -p "$OUT"
ADB=(adb)
[ $# -gt 0 ] && ADB=(adb -s "$1")

"${ADB[@]}" wait-for-device
sh_cmd() { "${ADB[@]}" shell "$1" > "$OUT/$2" 2>&1 || true; }

getprop_out() { "${ADB[@]}" shell getprop > "$OUT/build.prop" 2>&1 || true; }
getprop_out
sh_cmd 'cat /proc/cmdline' cmdline.txt
sh_cmd 'uname -a; cat /proc/version' kernel.txt
sh_cmd 'cat /proc/partitions' proc-partitions.txt
sh_cmd 'for u in /sys/class/block/*/uevent; do echo "== $u"; cat "$u"; done' uevent.txt
sh_cmd 'for p in /sys/class/block/*; do echo "== $p"; cat "$p/size" 2>/dev/null; done' sizes.txt
sh_cmd 'ls -l /dev/block/bootdevice/by-name/' by-name.txt
sh_cmd 'cat /proc/mounts' mounts.txt
sh_cmd 'lsmod' lsmod.txt
sh_cmd 'find /vendor/lib/modules /vendor_dlkm/lib/modules -maxdepth 2 -type f 2>/dev/null | sort' modules.txt
sh_cmd 'cat /vendor/lib/modules/modules.dep 2>/dev/null; cat /vendor/lib/modules/modules.load* 2>/dev/null' modules-meta.txt
sh_cmd 'find /vendor/firmware /vendor/firmware_mnt/image /bt_firmware -maxdepth 3 -type f 2>/dev/null | sort' firmware.txt
sh_cmd 'ls -l /vendor/lib/egl /vendor/lib/libgsl.so /vendor/lib64/egl 2>/dev/null' gles.txt
sh_cmd 'getprop ro.boot.slot_suffix; getprop ro.boot.hwc; getprop ro.product.device' device.txt
# LP (logical partition) metadata: where the free tail of super begins.
sh_cmd 'lpdump /dev/block/bootdevice/by-name/super 2>/dev/null || lpdump 2>/dev/null || echo "no lpdump"' lpdump.txt
sh_cmd 'cat /sys/class/block/sda*/size 2>/dev/null; cat /proc/bootconfig 2>/dev/null' misc.txt

# Host-side summary of partition names and sizes from uevent.txt.
python3 - "$OUT" <<'PY'
import os, re, sys
out = sys.argv[1]
text = open(os.path.join(out, 'uevent.txt'), errors='replace').read()
parts = []
for block in text.split('== '):
    lines = block.strip().splitlines()
    if not lines: continue
    d = dict(l.split('=', 1) for l in lines[1:] if '=' in l)
    if 'PARTNAME' in d:
        parts.append((d['PARTNAME'], d.get('MAJOR', '?'), d.get('MINOR', '?'), lines[0]))
with open(os.path.join(out, 'partitions.txt'), 'w') as f:
    f.write('# PARTNAME  MAJOR  MINOR  sysfs path  (from uevent.txt)\n')
    for p in sorted(parts):
        f.write('%-28s %5s %5s  %s\n' % p)
print('partitions found:', len(parts))
print('wrote', out)
PY

echo
echo "Next: compare out/probe/partitions.txt and out/probe/lpdump.txt with"
echo "      device/xiaomi/davinci/shim/davinci_board.h (SUPER_SECTORS_EXPECTED,"
echo "      KKSYS_START, KKSYS_LEN, KKDATA_PARTITION)."
