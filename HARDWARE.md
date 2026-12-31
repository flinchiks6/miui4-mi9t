# Разведка: Xiaomi Mi 9T / `davinci` (SM6150)

Всё ниже — факты из публичных исходников (проверено 2026-12-31 через GitHub API),
**не** с конкретного телефона. Для реальных смещений и имён разделов нужен
`./tools/probe-device.sh` и `out/probe/`. См. также [BLOBS.md](BLOBS.md).

## Устройство

| | |
|---|---|
| Модель | Xiaomi Mi 9T (глобалка, M1903F10G) / Redmi K20 (Китай, `davinciin`) |
| SoC | Qualcomm Snapdragon 730, SM6150 (`sdmsteppe`), 8 ядер Kryo 470 (2×A76 + 6×A55), 8 нм |
| GPU | Adreno 618, `TARGET_BOARD_PLATFORM_GPU := qcom-adreno618` |
| Экран | 6.39″ AMOLED 1080×2340, 440 dpi (`TARGET_SCREEN_DENSITY := 440`) |
| Wi-Fi / BT | qca_cld3, `BOARD_WLAN_DEVICE := qcwcn`, `WIFI_DRIVER_STATE_CTRL_PARAM := /dev/wlan` |
| Тач | Goodix GT9886 (`vendor/firmware/goodix_gt9886_limit_f10_*.tporder`) |
| Стоковая база | MIUI V12.1.4.0.RFJMIXM (Android 11), A-only (не A/B), UEFI bootloader |
| Динамические разделы | да, retrofit dynamic partitions: `BOARD_SUPER_PARTITION_BLOCK_DEVICES := cust system vendor` |

## Ядро 4.14 (не GKI)

Источник: [`LineageOS/android_kernel_xiaomi_sm6150`](https://github.com/LineageOS/android_kernel_xiaomi_sm6150),
`Makefile`: `VERSION=4 PATCHLEVEL=14 SUBLEVEL=357 EXTRAVERSION=-openela`.
Defconfig: `arch/arm64/configs/vendor/sdmsteppe-perf_defconfig` + `vendor/davinci.config`,
`TARGET_KERNEL_CONFIG := vendor/sdmsteppe-perf_defconfig`.

Ключевые опции (по `sdmsteppe-perf_defconfig` и `arch/arm64/configs/defconfig`):

| Опция | Значение | Что это меняет для порта |
|---|---|---|
| `CONFIG_COMPAT` | `y` | 32-битный EL0 («armeabi-v7a») работает нативно: не нужен 64-битный биндерный/ELF-трюк для userspace |
| `CONFIG_DEVTMPFS` / `CONFIG_DEVTMPFS_MOUNT` | `y` | `/dev` заполняется ядром; **не нужен** `make_dev()` из diting (GKI 5.10 его не было) |
| `CONFIG_ASHMEM` | `y` | ashmem KitKat есть |
| `CONFIG_ANDROID_BINDER_IPC` | `y` | binder есть |
| `CONFIG_ANDROID_BINDERFS` | `y` | binderfs есть; в `drivers/android/binder.c` классические `/dev/binder*` создаются **только** когда binderfs выключен → надо монтировать binderfs и делать symlink, как в diting |
| `CONFIG_ANDROID_BINDER_IPC_32BIT` | выставляется `AndroidKernel.mk` только если `TARGET_ARCH=arm` | в стоковом ядре его нет: драйвер говорит 64-битным UAPI `binder_size_t = __u64` → **нужны патчи 0002/0003** |
| `CONFIG_ION` | `y` (+ `drivers/staging/android/ion`) | аллокатор для gralloc — ION, а **не** dma-buf heaps (`/dev/qcom,system`) как на diting; `gralloc.davinci` должен быть проще |
| `CONFIG_DRM` / `CONFIG_DRM_SDE` / `CONFIG_QCOM_KGSL` | `y` | дисплей через `msm_drm`/SDE, GPU через KGSL (`/dev/kgsl-3d0`) |
| `CONFIG_QRTR` / `CONFIG_QRTR_SMD` | `y` | QMI поверх QRTR для RIL/сенсоров (аналог `ril/kkqmi.c`, `sensors/ssc.c`) |
| `CONFIG_USB_CONFIGFS_F_FS` | `y` | USB gadget configfs + FunctionFS для adb |
| `# CONFIG_PID_NS` | не задан | контейнерный вариант с `clone(CLONE_NEWPID)` (P2 diting) здесь недоступен |
| `CONFIG_MODVERSIONS` | `y` | стоковые `.ko` привязаны к своему ядру: пересобирать ядро нельзя без пересборки модулей |

Вывод: **переиспользуем стоковый kernel + стоковые модули как есть.**
Любая правка конфигурации ядра ломает `modversions` у vendor-модулей, поэтому
все адаптации делаются в userspace (патчи AOSP + shim-ы).

### Отличия от diting (GKI 5.10, SM8475)

| Проблема diting | На davinci |
|---|---|
| Нет devtmpfs, `/dev` собирали руками | Есть devtmpfs |
| Модули в vendor_boot ramdisk + отдельный boot ramdisk (v4 header) | Один boot.img **header v1**, `Image.gz-dtb`, offset ramdisk `0x01000000`, `BOARD_BOOTIMG_HEADER_VERSION := 1`, нет `vendor_boot` |
| GKI 5.10 + binderfs + 64-битный UAPI → патчи 0002/0003 | binder UAPI тоже 64-битный → патчи 0002/0003 **still нужны**; binderfs тоже нужен |
| dma-buf heaps + HIDL mapper stubs для gralloc | ION + SDE DRM, HIDL mapper stubs не нужны |
| `/dev/alarm` отсутствует → патчи 0006/0017 | надо проверить на устройстве (`/dev/alarm`); патчи оставлены на всякий случай |
| `opcust` (400 MiB) под `/data`, хвост `super` под `/system` | `opcust` у davinci может не быть: `cust` — физический блок-девайс **внутри** super, трогать нельзя. Кандидаты: `cache` (256 MiB) для тестов и хвост `super` под `kksystem`+`kkdata` |
| Bootloader лимит boot.img ~236 МБ | лимит `BOARD_BOOTIMAGE_PARTITION_SIZE := 134217728` (128 МиБ), но для `fastboot boot` лимит загрузчика надо измерить |

## Разделы (по `LineageOS/android_device_xiaomi_davinci/BoardConfig.mk`)

```
BOARD_SUPER_PARTITION_SIZE              := 6442450944   # 6 GiB
BOARD_SUPER_PARTITION_CUST_DEVICE_SIZE  := 1073741824   # 1 GiB  (cust)
BOARD_SUPER_PARTITION_SYSTEM_DEVICE_SIZE:= 3758096384   # 3.5 GiB (system)
BOARD_SUPER_PARTITION_VENDOR_DEVICE_SIZE:= 1610612736   # 1.5 GiB (vendor)
BOARD_SUPER_PARTITION_BLOCK_DEVICES     := cust system vendor
BOARD_SUPER_PARTITION_METADATA_DEVICE   := system
BOARD_QTI_DYNAMIC_PARTITIONS_SIZE       := 6438256640  # super - 4 MiB
BOARD_QTI_DYNAMIC_PARTITIONS_PARTITION_LIST := odm product system system_ext vendor
BOARD_BOOTIMAGE_PARTITION_SIZE          := 134217728
BOARD_CACHEIMAGE_PARTITION_SIZE         := 268435456
BOARD_RECOVERYIMAGE_PARTITION_SIZE      := 67108864
BOARD_DTBOIMG_PARTITION_SIZE            := 33554432
```

Логические разделы монтируются `first_stage_mount` с AVB (`vbmeta_system`), `/data` —
`userdata` (f2fs или ext4), `metadata`, `cache`, `misc`, `boot`, `recovery`, `dtbo`,
`modem`, `bluetooth`, `dsp`, `persist`, `efs`-подобные разделы (см. probe).

**Следствие:** как и на diting, безопасное место под нашу систему — **незанятый хвост
`super`**, который не описан в LP-метаданных (включая OTA-снапшоты). Точное значение
`KKSYS_START` надо снять с устройства: `lpdump`/`lpunpack`, последняя экстент-точка
и `/sys/class/block/<super>/size`. Проверка `PARTNAME=` в `/sys/class/block/*/uevent`
перед любой записью обязательна.

## Boot-образ

Из [`flinchiks6/twrp_device_xiaomi_davinci/BoardConfig.mk`](https://github.com/flinchiks6/twrp_device_xiaomi_davinci)
(«exact values from working davinci tree»):

```
BOARD_KERNEL_BASE := 0x00000000
BOARD_KERNEL_PAGESIZE := 4096
BOARD_KERNEL_TAGS_OFFSET := 0x00000100
BOARD_RAMDISK_OFFSET := 0x01000000
BOARD_BOOTIMG_HEADER_VERSION := 1
BOARD_KERNEL_IMAGE_NAME := Image.gz-dtb
BOARD_KERNEL_SEPARATED_DTBO := true
BOARD_KERNEL_CMDLINE := console=ttyMSM0,115200n8 androidboot.hardware=qcom
    androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1
    video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237
    service_locator.enable=1 swiotlb=1 androidboot.usbcontroller=a600000.dwc3
    firmware_class.path=/vendor/firmware_mnt/image earlycon=msm_geni_serial,0x880000
    loop.max_part=7 cgroup.memory=nokmem,nosocket androidboot.selinux=permissive
```

`androidboot.hardware=qcom` (а не `davinci`) — значит KitKat init импортирует
`/init.qcom.rc`, а не `/init.davinci.rc`; наш rc-файл надо явно прописать в
`init.rc` либо передать `androidboot.hardware=davinci` в cmdline. Это отражено в
`rootdir/init.davinci.rc` и `tools/mkboot.sh`.

## Прошивки и блобы (что потребовалось бы)

Из `proprietary-files.txt` LineageOS:

```
vendor/firmware/a615_zap.{b00,b01,b02,elf,mdt}   # Adreno zap shader
vendor/firmware/a618_gmu.bin                     # Adreno 618 GMU
vendor/firmware/a630_sqe.fw                      # Adreno SQE microcode
vendor/firmware/ipa_fws.*                        # IPA (мобильные данные)
vendor/firmware/tfa98xx.cnt                      # аудио
vendor/firmware/goodix_gt9886_limit_f10_*.tporder
vendor/lib/egl/libEGL_adreno.so, libGLESv2_adreno.so, eglSubDriverAndroid.so
vendor/lib/libgsl.so, libadreno_utils.so, libllvm-glnext.so, libllvm-qcom.so
vendor/lib64/egl/... (64-битные копии для стоковых демонов)
vendor/bin/cnss-daemon, vendor/bin/sensors.qti
```

Ничего из этого в репозитории нет — см. [BLOBS.md](BLOBS.md).

## Источники

- https://github.com/CaoBill0522/diting-kitkat-miuiv5
- https://github.com/LineageOS/android_kernel_xiaomi_sm6150
- https://github.com/LineageOS/android_device_xiaomi_davinci
- https://github.com/LineageOS/android_device_xiaomi_sm6150-common
- https://github.com/flinchiks6/twrp_device_xiaomi_davinci
- https://github.com/xiaomi-sm6150/android_device_xiaomi_davinci
- https://mirom.ezbox.idv.tw/en/phone/davinci/
- https://xdaforums.com/t/guide-complete-build-or-port-miui-rom-to-any-device.3250984/
