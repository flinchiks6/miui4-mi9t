#!/system/bin/sh
# Bind the KitKat adb gadget (configfs + FunctionFS, set up in init.davinci.rc)
# to the dwc3 UDC and keep it bound. On davinci the UDC is a600000.dwc3
# (androidboot.usbcontroller=a600000.dwc3 in the stock cmdline).
log() { echo "usbbind: $*" > /dev/kmsg; }
SSUSB=/sys/devices/platform/soc/a600000.ssusb
G=/config/usb_gadget/g1
UDC=a600000.dwc3

# adbd writes its descriptors and opens FunctionFS endpoints at start-up.
i=0
while [ ! -e /dev/usb-ffs/adb/ep1 ] && [ $i -lt 30 ]; do
    sleep 1
    i=$((i + 1))
done
log "ffs ep1 after ${i}s"

forced=0
while true; do
    if [ -e "/sys/class/udc/$UDC" ]; then
        if [ -z "$(cat $G/UDC)" ]; then
            echo "$UDC" > "$G/UDC"
            log "bound: UDC=$(cat $G/UDC), mode=$(cat $SSUSB/mode 2>/dev/null)"
        fi
        forced=0
    else
        forced=$((forced + 1))
        if [ "$forced" -eq 3 ] && [ -w "$SSUSB/mode" ]; then
            log "no UDC, forcing peripheral"
            echo peripheral > "$SSUSB/mode"
        fi
    fi
    sleep 2
done
