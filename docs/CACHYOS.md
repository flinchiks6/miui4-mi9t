# CachyOS (Arch-база)

**Да, на CachyOS всё тот же `./build.sh`** — отдельной версии сборки нет. Отличается
только подготовка хоста: `pacman` вместо `apt`, `docker.service` через systemd,
`repo` из `extra`, `android-tools` для adb/fastboot и (часто) btrfs.

```bash
./setup-cachyos.sh --check       # что не хватает, без изменений
./setup-cachyos.sh               # поставить ТОЛЬКО недостающее, без -Syu
cp build.conf.example build.conf # KK_NDK_DIR и т.д. (необязательно)
./build.sh --dry-run
./build.sh                       # или ./build.sh --install-ndk
```

Подробности по месту/ОЗУ общие: [HOST-REQUIREMENTS.md](HOST-REQUIREMENTS.md)
(~55–80 ГБ диска, 95 ГБ — впритык, лучше ≥120; 8 ГБ ОЗУ → `-j4`).

## Что делает `setup-cachyos.sh`

1. Проверяет `ID`/`ID_LIKE` из `/etc/os-release` (`cachyos`, `arch`, `archlinux`);
   на Ubuntu/Debian просто печатает отсылку к HOST-REQUIREMENTS.md и выходит.
2. Сопоставляет команды с пакетами Arch и ставит **только недостающие** через
   `pacman -S --needed` (без `-y`, без `-u`): `docker docker-buildx git curl
   python zip gzip unzip repo android-tools android-udev`. Системные обновления
   не трогаются, см. раздел ниже. Флаг `-y` добавляет `--noconfirm`.
3. `systemctl enable --now docker.service`, добавляет пользователя в группу
   `docker` (нужен перелогин или `newgrp docker`), проверяет `docker info`.
4. На btrfs снимает CoW (`chattr +C`) с `.cache/aosp` и `.cache/ccache`.
5. Ничего не собирает и не трогает телефон.

`KK_OS_RELEASE=/path/to/os-release ./setup-cachyos.sh --check` — переопределение
файла ОС для тестов/CI.

То же руками:

```bash
sudo pacman -S --needed docker docker-buildx git curl python zip gzip unzip \
                 repo android-tools android-udev
sudo systemctl enable --now docker.service
sudo usermod -aG docker "$USER"    # перелогиниться
docker info
```

## Без обновления всех пакетов (1003 в очереди)

По умолчанию скрипт **не обновляет систему**: `pacman -S --needed` без `-y` и `-u`.
Пока вы не запускали `pacman -Sy` / `-Syu`, локальная БД в
`/var/lib/pacman/sync` соответствует установленной системе, и pacman ставит
версии пакетов, собранные под ваши текущие библиотеки. Это не partial upgrade:
1003 ожидающих обновления пакета остаются нетронутыми. Сначала посмотрите план:

```bash
./setup-cachyos.sh --check      # --plan / --dry-run — то же
```

`--check` показывает список пакетов к установке, цели транзакции через
`pacman -S --needed --print-format` и число ожидающих обновлений (`pacman -Qu`
по локальной БД, без синхронизации), ничего не меняя. Затем `./setup-cachyos.sh`.

**Главное табу:** не запускайте `pacman -Sy`, `-Syu` (даже с отменой) или
`cachyos-rate-mirrors` перед установкой. После обновления БД `pacman -S` возьмёт
новейшие `docker`/`repo`/etc., которые потянут новые `glibc`/`systemd`/soname
зависимости — это и есть тот самый unsupported partial upgrade, который ломает
систему (подтверждение: [ArchWiki pacman](https://wiki.archlinux.org/title/Pacman),
[обсуждение CachyOS](https://discuss.cachyos.org/t/is-it-possible-to-reduce-the-update-frequency-in-cos/26527)).

Если `pacman -S` упал с **404**: зеркала уже выкинули старые версии, а локальная
БД на них ссылается. Три выхода, в порядке предпочтения:

1. **Archive-зеркало без апгрейда** — добавьте в КОНЕЦ `/etc/pacman.d/mirrorlist`
   (или в `Server` для нужного репозитория в `/etc/pacman.conf`, чтобы не менять
   обычные зеркала):
   ```
   Server = https://archive.archlinux.org/.all
   ```
   Для пакетов из репозитория `cachyos` старые файлы лежат на
   `https://archive.cachyos.org/archive/cachyos/`. После этого повторите
   `./setup-cachyos.sh` — система обновлена не будет.
2. `./setup-cachyos.sh --sync-db` → `pacman -Sy --needed`, с явным предупреждением.
   Риск partial upgrade, особенно при 1003 ожидающих пакетах; не рекомендуем.
3. `./setup-cachyos.sh --full-upgrade` → `pacman -Syu --needed`: официальный путь,
   который рекомендует [CachyOS FAQ](https://wiki.cachyos.org/cachyos_basic/faq/)
   для ошибки 404, но обновит все 1003 пакета (и, возможно, потребует разбора
   `.pacnew`).

Чтобы смотреть очередь обновлений безопасно (без изменения sync-БД): `checkupdates`
из `pacman-contrib`. И чем меньше в `need` (большинство утилит на CachyOS обычно
уже стоит), тем меньше шансов упереться в 404.

## Почему это работает именно на CachyOS

| Особенность | Что учтено |
|---|---|
| Arch rolling, Python 3.13/3.14 | `repo` из `extra` (на декабрь 2026 — 2.67-1, зависит от `git` и `python`), требует Python ≥ 3.6 → работает на хосте. Внутри Trusty только 3.4, поэтому `repo` никогда не запускается в контейнере |
| `pacman`, нет `apt`, 1003 пакета в очереди | `setup-cachyos.sh` ставит только недостающее через `pacman -S --needed`; подсказки `build.sh --only check` теперь тоже пишут `pacman -S repo` / `./setup-cachyos.sh` вместо `apt` |
| Docker из `extra`, демон не стартует сам | `systemctl enable --now docker.service` + группа `docker`; в `check` отдельная подсказка |
| Ядро `linux-cachyos` (Bore/EEVDF, sched-ext) | контейнер использует ядро хоста, но userspace Trusty (glibc 2.19) от этого не зависит; обратная совместимость syscall'ов сохраняется |
| glibc/LTO/Clang-оптимизированные пакеты хоста | компиляция идёт внутри образа `kk-build`; на хосте не нужны multilib, JDK 6, Python 2, 32-битные libs |
| `adb`/`fastboot` | пакет `android-tools`, `android-udev` для прав; если устройство не видно — переподключить/`udevadm control --reload` |
| Часто btrfs | `chattr +C` на пустых каталогах кэшей до `repo sync`, иначе 30+ ГБ git-объектов с CoW раздуваются; `docker` на btrfs может выбрать `btrfs` storage driver — это нормально, но медленнее ext4/xfs |
| NDK | `./build.sh --install-ndk` качает тот же `android-ndk-r25c-linux.zip` с dl.google.com. Либо AUR `android-ndk` + `KK_NDK_DIR=<путь>/toolchains/llvm/prebuilt/linux-x86_64/bin` в `build.conf` |
| arm64-хост (rare) | `--platform=linux/amd64` потребует `docker-buildx` и binfmt/qemu: `docker run --privileged --rm tonistiigi/binfmt --install amd64` |

## Если `[env]` падает на `apt-get update`

Ошибка вида `Ign http://old-releases.ubuntu.com trusty Release` + куча
`404 ... binary-amd64/Packages` — не проблема CachyOS и не повод делать
`pacman -Syu`: apt работает внутри контейнера `kk-build` (Ubuntu 14.04).
С декабря 2026 `old-releases.ubuntu.com` больше не содержит `dists/trusty*`
(14.04 ещё на Ubuntu Pro Legacy Support), поэтому `Dockerfile.build` теперь
перезаписывает `sources.list` на замороженный GA-релиз `trusty` с
`archive.ubuntu.com` (там же `universe` с `openjdk-6-jdk`) и публичные ESM
карманы `trusty-infra-security` / `trusty-infra-updates` с `esm.ubuntu.com`.
`./build.sh --only env` после `git pull` пересоберёт образ; проверить зеркала
можно `curl -fsS -o /dev/null <URL>/Release` (список в
[HOST-REQUIREMENTS.md](HOST-REQUIREMENTS.md), CI проверяет их на каждом пуше).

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
