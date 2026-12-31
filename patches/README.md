# Патчи к AOSP 4.4.4

18 патчей из [`CaoBill0522/diting-kitkat-miuiv5`](https://github.com/CaoBill0522/diting-kitkat-miuiv5)
(там они применены к 32-битному AOSP 4.4.4 под GKI 5.10 / SM8475). Первая строка
каждого файла `# project: <путь>` говорит, в каком git-проекте AOSP его применять;
`kk.sh` читает её автоматически. Формат — `git apply` (`diff --git`/`--- a/`/`+++ b/`),
поэтому патчи можно применять и вручную.

**Важно:** это не «проверено на davinci». Это отбор по исходникам ядра 4.14
(см. [HARDWARE.md](../HARDWARE.md)); графа «применимость» — гипотеза, которую
надо подтвердить на первой же сборке/загрузке. Патчи, отмеченные ⚠️, скорее всего
потребуют правки под 4.14.357 (binder UAPI, `/dev/alarm`, KGSL/ION).

| Патч | Проект | Зачем | На davinci |
|---|---|---|---|
| 0001-build-allow-openjdk6 | `build` | сборка с OpenJDK 6 | ✅ обязателен (Ubuntu 14.04) |
| 0002-bionic-binder-uapi-64bit | `bionic` | 64-битный `binder_size_t` для 32-битных процессов | ✅ ядро без `CONFIG_ANDROID_BINDER_IPC_32BIT` → UAPI 64-битный ⚠️ сверить протокол (8 vs 7) |
| 0003-frameworks-native-binder-64bit | `frameworks/native` | то же в servicemanager/binder lib | ✅ вместе с 0002 ⚠️ |
| 0004-system-core-kmsg-log-no-selinux | `system/core` | liblog → `/dev/kmsg`, без SELinux | ✅ |
| 0005-libselinux-disabled | `external/libselinux` | `is_selinux_enabled() = 0` | ✅ (permissive в cmdline) |
| 0006-frameworks-base-alarm-timerfd | `frameworks/base` | AlarmManager через timerfd | 🟡 если нет `/dev/alarm` (проверить) |
| 0007-system-core-elapsedrealtime-boottime | `system/core` | `CLOCK_BOOTTIME` | ✅ |
| 0008-system-core-healthd-no-battery | `system/core` | healthd без батареи | ✅ до появления battery HAL |
| 0009-system-core-mkbootfs-owners | `system/core` | корректные владельца/права в cpio | ✅ нужен `mkbootfs` |
| 0010-libhardware-legacy-wait-for-wlan0 | `hardware/libhardware_legacy` | ждать `wlan0` | ✅ для Wi-Fi (P6) |
| 0011-pixelflinger-32bpp-shortcuts | `system/core` | быстрый 32bpp софтверный рендер | ✅ контрольная точка P3 |
| 0012-bionic-linker-gnu-hash-packed-relocs | `bionic` | GNU hash, APS2/RELR, версионированные символы | ✅ для стокового `libEGL_adreno.so` ⚠️ версия VNDK может отличаться (Android 11 vs 12/13) |
| 0013-bionic-libc-vndk-compat | `bionic` | недостающие символы libc | ✅ вместе с 0012 ⚠️ |
| 0014-libcutils-vndk-compat | `system/core` | atrace/property_get_bool | ✅ вместе с 0012 ⚠️ |
| 0015-libsync-sync-file | `system/core` | `sync_file` ioctl | 🟡 для hw-рендера/SDE |
| 0016-egl-loader-sw-property | `frameworks/native` | `persist.kk.egl=sw` | ✅ аварийный переключатель GPU |
| 0017-frameworks-base-set-time-without-dev-alarm | `frameworks/base` | установка времени без `/dev/alarm` | 🟡 как 0006 |
| 0018-libhardware-legacy-vibrator-input-ff | `hardware/libhardware_legacy` | вибро через input FF | 🟡 P6 |

Легенда: ✅ брать как есть · 🟡 по результату проверки на устройстве · ⚠️ нужна адаптация.

## Чего здесь нет (потребуется написать под davinci)

- `gralloc.davinci`: DRM/SDE + **ION** (у diting dma-buf heaps + HIDL mapper stubs).
- `audio.primary.davinci`, `lights.davinci`, `sensors.davinci`, `libkkril`: HAL-ы под
  SM6150 (QMI/QRTR, SSC, tfa98xx).
- `libagmclient`/`kkagmd` (аудио-мост в 64-битный сток): на Android 11 аудио-стек
  другой, чем AGM/PAL Android 12/13.
- Патчи под `CONFIG_ANDROID_BINDERFS` в части cmdline (`binder_devices=`) — при
  необходимости монтируем binderfs из `init.davinci.rc`.

## Порядок применения

```bash
./kk.sh 'make -j$(nproc) systemimage'
```

`kk.sh` проходит по `patches/*.patch`, применяет `git apply --whitespace=nowarn`
в проекте из `# project:` и ставит маркер `.kkpatched/<имя>` в корне AOSP, чтобы
не применять дважды. Если патч не встал — смотреть `git apply --check` вручную
и править под конкретный `android-4.4.4_r2`.

Атрибуция: [NOTICE.md](../NOTICE.md).
