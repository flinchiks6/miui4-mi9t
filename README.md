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
| [**build.sh**](build.sh) | **вся сборка одним вызовом**: 8 стадий, `build.conf.example` |
| [docs/HOST-REQUIREMENTS.md](docs/HOST-REQUIREMENTS.md) | Ubuntu 24.04, сколько места и ОЗУ, что нужно поставить |
| [docs/CACHYOS.md](docs/CACHYOS.md), [setup-cachyos.sh](setup-cachyos.sh) | подготовка CachyOS / Arch: pacman, docker.service, btrfs CoW |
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

## Вся сборка одним скриптом

```bash
cp build.conf.example build.conf        # опционально: NDK, ядро, cmdline
./build.sh --dry-run                    # посмотреть план без выполнения
./build.sh                              # вся цепочка
./build.sh --status                     # что уже собрано
```

**Хост: Ubuntu 24.04 и CachyOS/Arch.** На CachyOS сначала
`./setup-cachyos.sh --check`, затем `./setup-cachyos.sh` — он ставит **только
недостающие** пакеты через `pacman -S --needed`, **не обновляя** остальные
(1003 в очереди не трогаются), поднимает `docker.service`, снимает CoW на btrfs.
Для полного обновления есть явный `--full-upgrade`. Дальше тот же `./build.sh`;
подробности в [CACHYOS.md](docs/CACHYOS.md).

**Ubuntu 24.04 подходит**: `repo` работает на хосте (Python 3.12), а контейнер
`kk-build` (Ubuntu 14.04 + JDK 6) только компилирует; apt в образе берёт
замороженный `trusty` с `archive.ubuntu.com` + публичные ESM-карманы
(`old-releases` больше не хранит 14.04). Места нужно ~55–80 ГБ (95 ГБ хватит впритык,
лучше ≥120), ОЗУ 8 ГБ на `-j4`. Подробности: [HOST-REQUIREMENTS.md](docs/HOST-REQUIREMENTS.md).

`build.sh` сам: проверит окружение (в т.ч. диск и ОЗУ) → снимет read-only
разведку с телефона (если он подключён) → соберёт docker-образ `kk-build`
→ `repo init/sync` AOSP 4.4.4 на хосте → применит 18 патчей → `make systemimage bootimage`
→ соберёт arm64 shim-ы NDK → вытащит `root`/`system` из docker volume →
соберёт `out/boot/kk-davinci.img` → прогонит MiCode patchrom (`stockrom.zip` →
`firstpatch` → `fullota`) → напишет `out/BUILD-REPORT.md` с SHA256.

```bash
./build.sh --only boot                  # одна стадия
./build.sh --from native               # с нужной стадии до конца
./build.sh --skip miui -j 16           # пропустить MIUI, 16 потоков
./build.sh --install-ndk               # скачать NDK, если его нет
./build.sh --boot                      # в конце fastboot boot (НЕ flash!)
```

Стадии: `check probe env aosp native boot miui package`. Переменные окружения
или `build.conf` (см. [build.conf.example](build.conf.example)) задают
`KK_NDK_DIR`, `KK_KERNEL`, `KK_CMDLINE` (например `kk.sys.start=...`), `KK_JOBS`, `KK_CCACHE_SIZE`,
`KK_AOSP_DIR`/`KK_CCACHE_DIR`, ветки AOSP/patchrom. Если телефон не подключён, `probe` просто
пропускается; если нет стокового ядра или NDK — скрипт честно скажет, что
положить и куда (см. [BLOBS.md](BLOBS.md)).

Для отладки отдельных шагов остаются и прямые вызовы:
`./tools/probe-device.sh`, `./kk.sh 'make -j8 systemimage bootimage'`,
`./tools/build-native.sh`, `./tools/mkboot.sh`. Но обычно достаточно `./build.sh`.

Подробности и зависимости — в [PLAN.md](PLAN.md) и [STATUS.md](STATUS.md).

## Благодарности

`CaoBill0522/diting-kitkat-miuiv5` — референсная реализация этой архитектуры на
SM8475; оттуда взяты патчи к AOSP и три общих shim-а. MiCode/patchrom — MIUI V5
kitkat. LineageOS / xiaomi-sm6150 — деревья устройства и ядро 4.14.
Детали: [NOTICE.md](NOTICE.md).
