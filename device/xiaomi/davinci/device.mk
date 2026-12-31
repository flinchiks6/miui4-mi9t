LOCAL_PATH := device/xiaomi/davinci

DEVICE_PACKAGE_OVERLAYS += $(LOCAL_PATH)/overlay

# AMOLED 1080x2340 @ 440 dpi; MIUI V5 patchrom density: XXHDPI.
PRODUCT_AAPT_CONFIG := normal xhdpi xxhdpi
PRODUCT_AAPT_PREF_CONFIG := xxhdpi

PRODUCT_PROPERTY_OVERRIDES += \
    ro.sf.lcd_density=440 \
    ro.opengles.version=196608 \
    debug.sf.no_hw_vsync=1 \
    ro.zygote.disable_gl_preload=1 \
    persist.sys.usb.config=adb \
    wifi.interface=wlan0 \
    ro.secure=0 \
    ro.adb.secure=0 \
    ro.debuggable=1 \
    persist.sys.strictmode.disable=1

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/rootdir/init.davinci.rc:root/init.davinci.rc \
    $(LOCAL_PATH)/rootdir/ueventd.davinci.rc:root/ueventd.davinci.rc \
    $(LOCAL_PATH)/rootdir/audio_policy.conf:system/etc/audio_policy.conf \
    $(LOCAL_PATH)/rootdir/media_codecs.xml:system/etc/media_codecs.xml \
    $(LOCAL_PATH)/egl.cfg:system/lib/egl/egl.cfg \
    $(LOCAL_PATH)/rootdir/wpa_supplicant.conf:system/etc/wifi/wpa_supplicant.conf \
    frameworks/native/data/etc/android.hardware.wifi.xml:system/etc/permissions/android.hardware.wifi.xml \
    frameworks/native/data/etc/android.hardware.bluetooth.xml:system/etc/permissions/android.hardware.bluetooth.xml \
    frameworks/native/data/etc/android.hardware.sensor.accelerometer.xml:system/etc/permissions/android.hardware.sensor.accelerometer.xml \
    frameworks/native/data/etc/android.hardware.sensor.light.xml:system/etc/permissions/android.hardware.sensor.light.xml \
    frameworks/native/data/etc/android.hardware.sensor.proximity.xml:system/etc/permissions/android.hardware.sensor.proximity.xml

# Baseline KitKat packages. Anything davinci-specific (gralloc, HALs, RIL,
# vendor GLES) is added in the corresponding phase, see ../../../PLAN.md.
PRODUCT_PACKAGES += \
    libGLES_android \
    audio.primary.default \
    audio_policy.default \
    local_time.default \
    power.default \
    wpa_supplicant \
    hostapd \
    dhcpcd.conf

PRODUCT_PROPERTY_OVERRIDES += \
    ro.lockscreen.disable.default=true \
    dalvik.vm.heapsize=256m \
    dalvik.vm.heapgrowthlimit=128m \
    dalvik.vm.heapstartsize=8m
