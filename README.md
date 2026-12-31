# MIUI V5 / Android 4.4.4 на Xiaomi Mi 9T (`davinci`)

> **English summary.** A from-scratch port of 32-bit AOSP 4.4.4 (KitKat) + MIUI V5
> (MiCode patchrom, `kitkat` branch) to the Xiaomi Mi 9T / Redmi K20 (`davinci`,
> Snapdragon 730 / SM6150), reusing the **stock 4.14 kernel and vendor blobs** through
> small shims. This repo is the source tree, device tree, patches and build tooling —
> **not a flashable ROM (yet)**. Stage P0 (research + skeleton) is done; see
> [STATUS.md](STATUS.md). Inspired by the 4PDA "Siski tests" MIUI V5 / Android 4.4.3
> port for Mi 9T Pro and by [diting-kitkat-miuiv5](https://github.com/CaoBill0522/diting-kitkat-miuiv5).

Порт того самого **MIUI V5 / Android 4.4.x** со скриншота (4PDA, тема «Siski tests»,
порт с Xiaomi Mi 3W, авторы 干诺 & voxelsy, на Mi 9T Pro 6/128), но на **Mi 9T**
(кодовое имя `davinci`, M1903F10G, не Pro). В скриншоте в «Что работает» заявлено
«Ускорение GPU (GPU acceleration)» — это и есть минимальная цель по железу:
экран, тач и рабочий hw-рендер Adreno 618, а не софтверный `libGLES_android`.

## Что здесь есть

| Файл | Зачем |
|---|---|
| [STATUS.md](STATUS.md) | что сделано, что дальше, чек-лист по железу |
| [PLAN.md](PLAN.md) | архитектура и пошаговый план (P0–P6) |
| [HARDWARE.md](HARDWARE.md) | разведка по `davinci`: ядро 4.14, `CONFIG_COMPAT`, binder, ION, разделы |
| [BLOBS.md](BLOBS.md) | какие проприетарные файлы нужны **с вашего телефона** и чего в репозитории нет |
| [patches/](patches/) | 18 патчей к AOSP 4.4.4, адаптированных из diting; [паспорт применимости](patches/README.md) |
| [device/xiaomi/davinci/](device/xiaomi/davinci/) | device tree для AOSP 4.4.4 + arm64 `/init` shim и нативные скрипты |
| [tools/](tools/) | сборка boot.img, cpio, probe устройства, сборка shim-ов |
| [docker/](docker/) | контейнер Ubuntu 14.04 + OpenJDK 6 для сборки KitKat |
| [kk.sh](kk.sh) | запуск команд в сборочном контейнере |

## Идея в двух словах

Ядро у `davinci` — **4.14, не GKI**, с `CONFIG_COMPAT=y` и `CONFIG_DEVTMPFS=y`,
то есть 32-битный userspace запускается нативнее, чем на diting (GKI 5.10).
Поэтому схема та же, но проще:

```
boot.img (v1, стоковый Image.gz-dtb + наш ramdisk, fastboot boot)
  └─ /init        arm64 статический shim: /dev/kmsg, модули, dm-linear для super
  └─ /init.kk     32-битный init AOSP 4.4.4 (настоящий KitKat)
  └─ /system      32-битный AOSP 4.4.4 + MIUI V5 (patchrom), в ramdisk или ext4 в хвосте super
  └─ /vendor      стоковые 64-битные демоны/прошивки только для чтения, через kkchroot
```

Стоковые `/system`, `/vendor`, `/product` не перепрошиваются; тесты только через
`fastboot boot`, чтобы в любой момент вернуться к стоковой прошивке перезагрузкой.

## ⚠️ Важно

- Это **исследовательский проект**, а не готовая прошивка. Ни одного байта на телефон
  сейчас не пишется: ни EFS, ни persist, ни super, ни userdata.
- Прежде чем запускать что-то с разделами: полный бэкап **всех** разделов
  (особенно `efs`, `persist`, `modem`, `cust`, `super`), разблокированный bootloader,
  рабочий `fastboot`, и понимание [PLAN.md](PLAN.md).
- Проприетарные блобы, бэкапы и ключи в репозиторий не кладём (см. [.gitignore](.gitignore)
  и [BLOBS.md](BLOBS.md)).
- Проект не связан с авторами порта с 4PDA и с Xiaomi; MIUI V5 — проприетарная
  прошивка, распространять её можно только по правилам MiCode patchrom.

## Быстрый старт (для разработки)

```bash
# 1. Снять разведку со своего Mi 9T (ничего не пишет)
./tools/probe-device.sh                  # adb, сохраняет в out/probe/
cat out/probe/partitions.txt

# 2. Собрать AOSP 4.4.4 (Ubuntu 14.04 + JDK 6 в контейнере)
docker build -t kk-build -f docker/Dockerfile.build docker/
./kk.sh 'make -j$(nproc) systemimage'

# 3. Собрать arm64 shim-ы (NDK, путь через NDK_DIR)
NDK_DIR=/path/to/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin ./tools/build-native.sh

# 4. Собрать boot.img и загрузить БЕЗ прошивки
./tools/mkboot.sh
fastboot boot out/boot/kk-davinci.img
```

Подробности и зависимости — в [PLAN.md](PLAN.md) и [STATUS.md](STATUS.md).

## Благодарности

`CaoBill0522/diting-kitkat-miuiv5` — референсная реализация этой архитектуры на
SM8475; оттуда взяты патчи к AOSP и три общих shim-а. MiCode/patchrom — MIUI V5
kitkat. LineageOS / xiaomi-sm6150 — деревья устройства и ядро 4.14.
Детали: [NOTICE.md](NOTICE.md).
