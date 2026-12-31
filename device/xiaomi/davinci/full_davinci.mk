# AOSP 4.4.4 on Xiaomi Mi 9T / Redmi K20 (davinci, SM6150), 32-bit userspace.
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)
$(call inherit-product, device/xiaomi/davinci/device.mk)

PRODUCT_NAME := full_davinci
PRODUCT_DEVICE := davinci
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := M1903F10G
