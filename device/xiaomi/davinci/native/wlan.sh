#!/system/bin/sh
# Wi-Fi bring-up for davinci (phase P6). qca_cld3 is loaded by kkshim from
# /kk/modules/modules.load; cnss2 powers the chip when /dev/wlan gets "ON".
# Firmware must be reachable by the kernel firmware loader: either in
# /lib/firmware of the ramdisk or via firmware_class.path=/vendor/firmware_mnt/image
# from the stock cmdline.
log() { echo "wlan: $*" > /dev/kmsg; }
echo 1 > /sys/kernel/cnss/fs_ready 2>/dev/null || log "no cnss fs_ready"
i=0
while [ ! -e /dev/wlan ] && [ $i -lt 10 ]; do sleep 1; i=$((i + 1)); done
[ -e /dev/wlan ] || { log "no /dev/wlan (is qca_cld3 loaded?)"; exit 1; }
echo ON > /dev/wlan
log "ON written"
i=0
while [ ! -e /sys/class/net/wlan0 ] && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
log "wlan0 after ${i}s: $(ls /sys/class/net)"
