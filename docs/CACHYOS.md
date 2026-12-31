# CachyOS (Arch-база)

**Да, на CachyOS всё тот же `./build.sh`** — отдельной версии сборки нет. Отличается
только подготовка хоста: `pacman` вместо `apt`, `docker.service` через systemd,
`repo` из `extra`, `android-tools` для adb/fastboot и (часто) btrfs.

```bash
./setup-cachyos.sh --check       # что не хватает, без изменений
./setup-cachyos.sh               # поставить и настроить
cp build.conf.example build.conf # KK_NDK_DIR и т.д. (необязательно)
./build.sh --dry-run
./build.sh                       # или ./build.sh --install-ndk
```

Подробности по месту/ОЗУ общие: [HOST-REQUIREMENTS.md](HOST-REQUIREMENTS.md)
(~55–80 ГБ диска, 95 ГБ — впритык, лучше ≥120; 8 ГБ ОЗУ → `-j4`).

## Что делает `setup-cachyos.sh`

1. Проверяет `ID`/`ID_LIKE` из `/etc/os-release` (`cachyos`, `arch`, `archlinux`);
   на Ubuntu/Debian просто печатает отсылку к HOST-REQUIREMENTS.md и выходит.
2. Сопоставляет команды с пакетами Arch и ставит недостающие через
   `pacman -Syu --needed` (на rolling-релизе только полное обновление):
   `docker docker-buildx git curl python zip gzip unzip repo android-tools android-udev`.
   Флаг `-y` добавляет `--noconfirm`.
3. `systemctl enable --now docker.service`, добавляет пользователя в группу
   `docker` (нужен перелогин или `newgrp docker`), проверяет `docker info`.
4. На btrfs снимает CoW (`chattr +C`) с `.cache/aosp` и `.cache/ccache`.
5. Ничего не собирает и не трогает телефон.

`KK_OS_RELEASE=/path/to/os-release ./setup-cachyos.sh --check` — переопределение
файла ОС для тестов/CI.

То же руками:

```bash
sudo pacman -Syu docker docker-buildx git curl python zip gzip unzip \
                 repo android-tools android-udev
sudo systemctl enable --now docker.service
sudo usermod -aG docker "$USER"    # перелогиниться
docker info
```

## Почему это работает именно на CachyOS

| Особенность | Что учтено |
|---|---|
| Arch rolling, Python 3.13/3.14 | `repo` из `extra` (на декабрь 2026 — 2.67-1, зависит от `git` и `python`), требует Python ≥ 3.6 → работает на хосте. Внутри Trusty только 3.4, поэтому `repo` никогда не запускается в контейнере |
| `pacman`, нет `apt` | `setup-cachyos.sh`; подсказки `build.sh --only check` теперь тоже пишут `pacman -S repo` / `./setup-cachyos.sh` вместо `apt` |
| Docker из `extra`, демон не стартует сам | `systemctl enable --now docker.service` + группа `docker`; в `check` отдельная подсказка |
| Ядро `linux-cachyos` (Bore/EEVDF, sched-ext) | контейнер использует ядро хоста, но userspace Trusty (glibc 2.19) от этого не зависит; обратная совместимость syscall'ов сохраняется |
| glibc/LTO/Clang-оптимизированные пакеты хоста | компиляция идёт внутри образа `kk-build`; на хосте не нужны multilib, JDK 6, Python 2, 32-битные libs |
| `adb`/`fastboot` | пакет `android-tools`, `android-udev` для прав; если устройство не видно — переподключить/`udevadm control --reload` |
| Часто btrfs | `chattr +C` на пустых каталогах кэшей до `repo sync`, иначе 30+ ГБ git-объектов с CoW раздуваются; `docker` на btrfs может выбрать `btrfs` storage driver — это нормально, но медленнее ext4/xfs |
| NDK | `./build.sh --install-ndk` качает тот же `android-ndk-r25c-linux.zip` с dl.google.com. Либо AUR `android-ndk` + `KK_NDK_DIR=<путь>/toolchains/llvm/prebuilt/linux-x86_64/bin` в `build.conf` |
| arm64-хост (rare) | `--platform=linux/amd64` потребует `docker-buildx` и binfmt/qemu: `docker run --privileged --rm tonistiigi/binfmt --install amd64` |

## После настройки

Стадии и флаги идентичны Ubuntu: `./build.sh --only boot`, `--from native`,
`--skip miui`, `-j 8`, `--status`, `--boot` (только `fastboot boot`, не прошивка).
Деревья лежат в `.cache/aosp`, `.cache/ccache`, `out/patchrom` — всё в
`.gitignore`. При нехватке места вынесите их в `build.conf`:

```bash
KK_AOSP_DIR=/mnt/ext4/aosp
KK_CCACHE_DIR=/mnt/ext4/ccache
KK_CCACHE_SIZE=5G
```

Известный нюанс старого AOSP — `make` 4.0 в Trusty и ошибка
`*** mixed implicit and normal rules`; он не зависит от хоста, см.
[HOST-REQUIREMENTS.md](HOST-REQUIREMENTS.md).
