# BoardConfig for the 32-bit AOSP 4.4.4 (KitKat) userspace on davinci.
# The stock 4.14 kernel and its vendor modules are reused unchanged; boot.img
# is packed outside the AOSP build by tools/mkboot.sh.
# See ../../../HARDWARE.md for the values taken from the stock/LineageOS trees.

TARGET_ARCH := arm
TARGET_ARCH_VARIANT := armv7-a-neon
TARGET_CPU_VARIANT := cortex-a15
TARGET_CPU_ABI := armeabi-v7a
TARGET_CPU_ABI2 := armeabi
TARGET_CPU_SMP := true
ARCH_ARM_HAVE_TLS_REGISTER := true

# Init imports /init.${ro.hardware}.rc. On davinci the stock cmdline says
# androidboot.hardware=qcom, so tools/mkboot.sh overrides it to "davinci".
TARGET_BOARD_PLATFORM := sm6150
TARGET_BOOTLOADER_BOARD_NAME := sm6150
TARGET_NO_BOOTLOADER := true
TARGET_NO_RADIOIMAGE := true
TARGET_NO_KERNEL := true

TARGET_USERIMAGES_USE_EXT4 := true
BOARD_SYSTEMIMAGE_PARTITION_SIZE := 805306368      # 768 MiB: kksystem in super tail
BOARD_USERDATAIMAGE_PARTITION_SIZE := 268435456    # 256 MiB: cache, labelled kkdata
BOARD_FLASH_BLOCK_SIZE := 4096

# hwui on the stock Adreno 618 GLES driver (P4). Until gralloc.davinci exists,
# the software renderer (libGLES_android) is the fallback.
USE_OPENGL_RENDERER := true
BOARD_EGL_CFG := device/xiaomi/davinci/egl.cfg
TARGET_DISABLE_TRIPLE_BUFFERING := false
NUM_FRAMEBUFFER_SURFACE_BUFFERS := 2

BOARD_HAVE_BLUETOOTH := true
BOARD_BLUETOOTH_BDROID_BUILDCFG_INCLUDE_DIR := device/xiaomi/davinci/bluetooth/include

# Wi-Fi: qca_cld3 over cnss2, /dev/wlan ON/OFF, cfg80211/nl80211. The driver
# is loaded by the shim/native scripts at boot, so no WIFI_DRIVER_MODULE_PATH:
# libhardware_legacy then treats it as always loaded (patch 0010 waits wlan0).
BOARD_WLAN_DEVICE := qcwcn
WPA_SUPPLICANT_VERSION := VER_0_8_X
BOARD_WPA_SUPPLICANT_DRIVER := NL80211
BOARD_WPA_SUPPLICANT_PRIVATE_LIB := lib_driver_cmd_qcwcn
BOARD_HOSTAPD_DRIVER := NL80211
BOARD_HOSTAPD_PRIVATE_LIB := lib_driver_cmd_qcwcn
WIFI_DRIVER_DEFAULT := qca_cld3
WIFI_DRIVER_STATE_CTRL_PARAM := "/dev/wlan"
WIFI_DRIVER_STATE_OFF := "OFF"
WIFI_DRIVER_STATE_ON := "ON"

# MIUI patchrom merges smali into framework.jar etc.: /system must be deodexed
# (classes.dex inside every jar and apk).
WITH_DEXPREOPT := false
