# План порта (архитектура и фазы)

Этот документ — «как и почему». Текущее состояние: [STATUS.md](STATUS.md),
факты о железе: [HARDWARE.md](HARDWARE.md).

## 0. Ограничения, принятые сразу

1. **Никакой перепрошивки стоковых разделов на этапе тестов.** Только
   `fastboot boot out/boot/kk-davinci.img`. Перезагрузка = возврат к стоку.
   Запись в `super`/`cache` допускается только после бэкапа и только в область,
   не описанную в LP-метаданных.
2. **Стоковое ядро 4.14 и стоковые `.ko` не пересобираются.** `CONFIG_MODVERSIONS=y`
   привязывает модули к ядру; пересборка конфига ломает все vendor-модули.
   Все адаптации — в userspace.
3. **32-битный AOSP 4.4.4** (`TARGET_ARCH := arm`), потому что MIUI V5 patchrom
   существует только для KitKat (AOSP/CM11 4.4.x). `CONFIG_COMPAT=y` даёт 32-битный EL0.
4. **64-битный статический `/init`-shim** как PID 1: грузит модули, монтирует
   `/data` и (опционально) `/system`, логирует в `/dev/kmsg`, затем запускает
   KitKat `/init.kk` и супервизит его. arm64 выбран не из-за отсутствия 32-битного
   EL0 (он есть), а чтобы тот же бинарник можно было использовать со стоковыми
   64-битными демонами в chroot.
5. **MIUI V5** ставится поверх уже собранного KitKat `/system` методом MiCode
   patchrom (`kitkat` ветка, 3-way smali merge), а не распаковкой чужого зипа.

## 1. Boot chain

```
UEFI/ABL ──> boot.img (v1)
              ├─ Image.gz-dtb        (стоковый kernel, dtbo отдельно)
              ├─ ramdisk.gz          (наш cpio, gzip)
              │    ├─ /init           kkshim (arm64, static)
              │    ├─ /init.kk        init AOSP 4.4.4 (arm, static)
              │    ├─ /init.rc        KitKat init.rc + import /init.davinci.rc
              │    ├─ /init.davinci.rc
              │    ├─ /ueventd.davinci.rc
              │    ├─ /system/...     32-битный AOSP (+ позже MIUI V5) или пусто
              │    ├─ /kk/modules/... стоковые .ko, которых нет в ramdisk ядра
              │    ├─ /kk/*.sh        нативные bring-up скрипты
              │    └─ /lib/firmware/  Adreno/WLAN/audio firmware (для kernel fw loader)
              └─ cmdline: стоковая + printk.devkmsg=on log_buf_len=8M
                          androidboot.hardware=davinci kk.stage= kk.system= ...
```

`kkshim` (см. `device/xiaomi/davinci/shim/kkshim.c`):

| Шаг | Действие | Отличие от diting |
|---|---|---|
| 0 | `mount proc/sysfs`, открыть `/dev/kmsg`, `/dev/pmsg0`, прочитать cmdline | devtmpfs ядро уже смонтировало: `make_dev()` не нужен |
| 1 | Прочитать `modules.dep`/`modules.softdep`/`modules.options` из `/lib/modules` или `/kk/modules`, загрузить модули через `finit_module` | нет vendor_boot ramdisk; список модулей снимаем с устройства |
| 2 | Создать `/dev/block/*` из `/sys/class/block/*/dev` (если devtmpfs не дал by-name) | как на diting |
| 3 | Найти `super` по `PARTNAME=`, сверить число секторов с `SUPER_SECTORS`, создать `dm-linear` «kk_sys» на «хвосте», проверить ext4 magic 0x53ef + label `kksystem`, смонтировать `/system` ro | схема та же, **числа другие и снимаются с устройства** |
| 4 | `/data`: раздел с меткой `kkdata` (кандидат `cache`) или tmpfs; никогда не `userdata` без явного согласия | diting использовал `opcust`, у davinci его может не быть |
| 5 | `fork` + `execv("/init.kk")`, supervise: реп орфанов, dead-man switch `/dev/.kk_keep`, дамп лога и reboot | как на diting |

Диагностика без экрана: `kk.stage=N` (остановиться/перезагрузиться после шага N),
`kk.chain=1` (вернуться в стоковый init), `kk.system=ramdisk`, `/dev/kmsg` +
pstore/pmsg, дамп `klogctl` + `/proc/*/stat` в слот раздела `oops` (если есть).

## 2. Пользовательские пространства и граница 32/64

| Пространство | Битность | Содержимое |
|---|---|---|
| KitKat root (`/`) | 32 | init, toolbox, servicemanager, surfaceflinger, zygote, MIUI framework/apps |
| Стоковое дерево (chroot) | 64 | `/vendor/bin/*`, HIDL-сервисы, `netmgrd`, `cnss-daemon`, `sensors.qti`, audio HAL |

`kkchroot` (arm64 static) запускает 64-битные демоны в смонтированном только для
чтения стоковом дереве; `kklogd` эмулирует `/dev/socket/logdw`; `kkdm` создаёт
read-only `dm-linear` устройства (в KitKat нет `dmsetup`).

## 3. Известные несовместимости KitKat ↔ ядро/vendor 4.14

Решаются патчами из [patches/](patches/README.md):

- **Binder:** драйвер 4.14 (без `CONFIG_ANDROID_BINDER_IPC_32BIT`) говорит
  64-битным `binder_size_t`/`binder_uintptr_t`; KitKat bionic и servicemanager
  ожидают 32-битные поля → 0002 + 0003. binderfs монтируется в `init.davinci.rc`.
- **SELinux:** сток permissive, но policy KitKat не подходит → 0004/0005,
  логирование liblog в `/dev/kmsg` (в KitKat нет logd).
- **Таймеры:** нет `/dev/alarm` на современных ядрах → 0006/0007/0017
  (timerfd, `CLOCK_BOOTTIME`, установка времени).
- **Linker/ libc:** стоковые 32-битные `libEGL_adreno.so`/`libgsl.so` собраны под
  новый Android (GNU hash, RELR/APS2, версионированные символы, VNDK-символы)
  → 0012/0013/0014. Это ключ к «ускорению GPU».
- **Графика:** `libpixelflinger` 32bpp (0011), `libsync`/`sync_file` (0015),
  переключатель `persist.kk.egl=sw` (0016), `mkbootfs` владельцы (0009).
- **Wi-Fi / вибро:** ожидание `wlan0` (0010), вибро через input FF (0018).
- **Сборка:** OpenJDK 6 (0001), `healthd` без батареи (0008).

## 4. Фазы

### P0 — Разведка и каркас ✅
Скриншот → цель; diting как референс; разведка davinci; выбор архитектуры;
документы, device tree, shim-ы, паспорт патчей, сборщик boot.img, probe,
**единый оркестратор `build.sh`** (стадии `check probe env aosp native boot miui
package`, `--dry-run`, `--only`, `--from`, `--skip`, `--status`, `build.conf`).

### P1 — Сборочная среда и AOSP 4.4.4 ⬜
`docker/Dockerfile.build` (Ubuntu 14.04 amd64, OpenJDK 6, 32-битные libs,
apt = archive.ubuntu.com GA `trusty` + публичные ESM-infra карманы, т.к.
`old-releases` убрал Trusty), `repo` на хосте Ubuntu 24.04
(Python 3.12; в Trusty только 3.4) → дерево в bind mount `KK_AOSP_DIR`,
`repo init -u https://android.googlesource.com/platform/manifest -b android-4.4.4_r2 --depth=1`,
`kk.sh` синхронизирует `device/xiaomi/davinci/` и применяет патчи (идентификатор
проекта в первой строке `# project: ...`), `lunch full_davinci-eng`,
`make systemimage bootimage` (`bootimage` нужен, чтобы появился `root/`).
Всё это делает `./build.sh` стадиями `env` + `aosp`. Результат: 32-битный
`/system` + `/root` в `/srv/aosp/out/target/product/davinci/` (docker volume).

### P2 — Первый boot (без экрана) ⬜
`tools/build-native.sh` (NDK, static arm64), `tools/mkboot.sh` (header v1,
`Image.gz-dtb`, gzip ramdisk), `fastboot boot`, `/dev/kmsg` через
`adb`/`fastboot oem` или pstore, `kk.stage` для бисекта. Критерий: `adb shell`
в KitKat userspace и `servicemanager` жив.

### P3 — Экран, тач, софтверный рендер ⬜
`msm_drm` + панель (SDE), `ueventd.davinci.rc` (`/dev/dri/*`, `/dev/kgsl-3d0`,
`/dev/ion`), `gralloc.davinci` на DRM + **ION** (не dma-buf heaps!),
`libGLES_android` как контрольная точка, затем `bootanimation`.

### P4 — Ускорение GPU ( Adreno 618 ) ⬜ — цель из скриншота
Стоковые 32-битные `libEGL_adreno.so`, `libGLESv2_adreno.so`, `libgsl.so`,
`libadreno_utils.so`, `libllvm-glnext.so`, `libllvm-qcom.so` в
`/system/vendor/lib/egl`; firmware `a618_gmu.bin`, `a630_sqe.fw`, `a615_zap.*`
в ramdisk `/lib/firmware`; linker-патчи 0012–0014; `persist.kk.egl=sw` как
аварийный переключатель. Критерий: `gltest` показывает `Adreno (TM) 618`,
а не `Android PixelFlinger`.

### P5 — MIUI V5 через patchrom ⬜
`repo init -u https://github.com/MiCode/patchrom.git -b kitkat` (ветка `kitkat`,
`default.xml`: `patchrom_build`, `patchrom_android`, `patchrom_miui`,
`patchrom_tools`), `. build/envsetup.sh`, `make workspace` → `make firstpatch`
→ `make fullota`, `stockrom.zip` из `tools/mksystem.sh`,
config в `patchrom/davinci/makefile` (плотность `XXHDPI`, список оставляемых
AOSP-приложений и удаляемых китайских MIUI-сервисов), 3-way smali merge,
resource-id remap, `customize_zip.sh`, подпись. Критерий: первый экран
«欢迎使用 MIUI», как на 4PDA.

### P6 — Периферия ⬜ (не минимальная цель)
Wi-Fi (`/dev/wlan`, qca_cld3, wpa_supplicant KitKat), Bluetooth, audio (стоковый
HAL в chroot + FIFO-мост), сенсоры/автояркость, вибро, фонарик, RIL (QMI/QRTR,
`libkkril`), мобильные данные (`netmgrd`/IPA), затем камера, GPS, NFC, FOD,
поп-ап камера (`motor/`), заряд/батарея.

## 5. Риски

| Риск | Митигация |
|---|---|
| Потеря IMEI/калибровок (EFS, persist, modem) | ничего не пишем; полный бэкап разделов до любых экспериментов |
| `super` хвост используется стоковой OTA под снапшоты | смотреть LP-метаданные, включая snapshot; проверять метку ext4 перед монтированием; `kk.system=ramdisk` как fallback |
| boot.img больше лимита загрузчика | `BOARD_BOOTIMAGE_PARTITION_SIZE` 128 МиБ; держать `/system` в хвосте super, а не в ramdisk на постоянной основе |
| 32-битный KitKat не грузит 64-битные vendor `.so` | раздельные деревья + `kkchroot`, только 32-битные копии GLES в `/system/vendor/lib` |
| Патчи diting не встают на 4.4.4_r2 «как есть» | паспорт применимости в `patches/README.md`; `kk.sh` применяет по одному и помечает `.kkpatched/<имя>` |
| MIUI V5 китайская, без GApps/сервисов | оставляем AOSP-приложения, убираем сетевые MIUI-сервисы, как в diting |

## 6. Что нужно от владельца телефона

1. Результат `./tools/probe-device.sh` (без личных данных: только разделы,
   cmdline, модули, firmware, getprop).
2. Стоковая прошивка той же версии, что стоит на телефоне (для блобов и kernel).
3. Полный бэкап разделов **вне** этого репозитория.
4. Терпение: один скрипт запускает сборку, но P1–P5 — это недели сборок,
   rejected-ханков patchrom и перезагрузок. `firstpatch` при конфликтах
   останавливается с просьбой разрешить `*.rej` вручную.
