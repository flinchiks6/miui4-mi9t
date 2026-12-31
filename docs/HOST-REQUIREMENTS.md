# Хост: Ubuntu 24.04, место и память

> Для **CachyOS / Arch** см. [CACHYOS.md](CACHYOS.md) и `./setup-cachyos.sh`;
> место, ОЗУ и сама сборка (`./build.sh`) одинаковы, отличается установка пакетов.

Коротко: **Ubuntu 24.04 подходит**. Внутри контейнера всё равно Ubuntu 14.04
(там нужен JDK 6 для AOSP 4.4.4), а хост отдаёт только ядро, docker, `repo` и
файлы. Но есть три вещи, которые пришлось учесть именно для 24.04 — они уже
исправлены в `build.sh` / `Dockerfile.build`.

## Что поменялось под 24.04

| Проблема | Решение в репозитории |
|---|---|
| Актуальный `repo` требует Python ≥ 3.6 (проверено: `MIN_PYTHON_VERSION_HARD = (3,6)`), а в Trusty Python 3.4 | `repo init/sync` выполняется **на хосте** (у 24.04 Python 3.12); деревья AOSP и patchrom лежат в bind mount'ах `KK_AOSP_DIR`/`KK_PATCHROM_DIR`, контейнер только компилирует |
| Trusty EOL: `old-releases.ubuntu.com` убрал `dists/trusty*` (14.04 ещё в Ubuntu Pro Legacy Support до 2029), отсюда 404 на все `Packages` | `Dockerfile.build` сам перезаписывает `sources.list`: замороженный GA-релиз `trusty` с `archive.ubuntu.com` (в `universe` лежит `openjdk-6-jdk`) + публичные ESM-карманы `trusty-infra-security`/`trusty-infra-updates` с `esm.ubuntu.com`. HTTPS, `-o Acquire::Check-Valid-Until=false -o Acquire::Retries=0` |
| `ccache -M 50G` съел бы почти весь диск | лимит `KK_CCACHE_SIZE` (по умолчанию **10G**) задаётся из `build.conf` |
| На 24.04 нет `python` (Python 2) | все наши скрипты на `python3`; Python 2 нужен только внутри образа (установлен) |
| 32-битные libs хоста | не нужны: `libc6-dev-i386`, `lib32z1-dev` и т.д. внутри образа |

### Если `docker build` падает на `apt-get update`

Первое, что надо проверить — живы ли три зеркала из `Dockerfile.build` (CI делает
это на каждом пуше, шаг «Trusty apt sources still alive»):

```bash
for u in https://archive.ubuntu.com/ubuntu/dists/trusty/Release \
         https://esm.ubuntu.com/ubuntu/dists/trusty-infra-security/Release \
         https://esm.ubuntu.com/ubuntu/dists/trusty-infra-updates/Release; do
    curl -fsS --max-time 15 -o /dev/null "$u" || echo "МЁРТВ: $u"
done
```

`build.sh` на стадии `env` делает такую же проверку сам и предупреждает заранее,
а `docker build` идёт с `--progress=plain`, чтобы были видны все строки apt.
Слои в `Dockerfile.build` разделены: при падении сразу видно, упал ли
`apt-get update` или `apt-get install`; во втором случае автоматически
печатаются `apt-cache policy` и `apt-get -s install` с точным конфликтом
зависимостей. Если снова `exit code: 100`, пришлите строки с `E:`/`W:` —
код 100 сам по себе означает только «apt завершился неудачно».
Если видите `Ign ... Release` + `404 ... binary-amd64/Packages` для
`old-releases.ubuntu.com` — это старый Dockerfile: обновите репозиторий
(`git pull`) и пересоберите образ (`./build.sh --only env`). `pacman`/хост тут
ни при чём: apt работает **внутри** Trusty-контейнера, обновления CachyOS не
нужны.

Установка на чистой Ubuntu 24.04:

```bash
sudo apt update
sudo apt install -y docker.io git curl python3 zip gzip repo \
                    adb fastboot unzip ca-certificates
sudo usermod -aG docker "$USER"      # перелогиниться
docker info                          # проверить
git config --global user.name  "Your Name"        # опционально: build.sh подставляет
git config --global user.email "you@example.com"  # временные значения через GIT_CONFIG_*
cp build.conf.example build.conf      # KK_NDK_DIR и т.д.
./build.sh --dry-run
./build.sh
```

Если `repo` не ставится из apt, `build.sh` сам скачает launcher в `.cache/bin/repo`
(на хосте с Python 3.12 он работает). NDK: `./build.sh --install-ndk` или
`KK_NDK_DIR=...` в `build.conf`. **На хосте arm64** образ `--platform=linux/amd64`
потребует binfmt/qemu (`docker run --privileged --rm tonistiigi/binfmt --install amd64`).

Известный нюанс старого AOSP: `make` 4.0 (как раз в Trusty) иногда падает с
`*** mixed implicit and normal rules`. Если встретите — соберите make 3.81/4.1
в контейнере или разбейте правило в `build/core`. В остальном схема повторяет
успешную сборку diting на Trusty.

## Сколько нужно места

Оценки для полного цикла `./build.sh` (AOSP 4.4.4_r2 с `--depth=1`, `repo sync -c`):

| Что | ГБ |
|---|---|
| Образ `kk-build` (Trusty + JDK6 + инструменты) | ~1.5 |
| Дерево AOSP (исходники + `.repo`, shallow) | 25–35 |
| `out/` после `make systemimage bootimage` | 8–15 |
| `ccache` (лимит 10G) | до 10 |
| NDK r25c (если `--install-ndk`) | ~3 |
| MiCode patchrom `kitkat` + `out/ZIP` + зипы | 2–4 |
| Стоковое ядро, firmware, модули, бэкапы разделов | 1–10 (`super` = 6) |
| **Итого** | **~55–80** |

Для сравнения: по отчётам о сборке KitKat без `--depth`/`-c` дерево разрастается
до ~58 ГБ (из них исходников ~9.5 ГБ), а официальные требования к современному
AOSP — 100 ГБ на checkout и 150 ГБ на сборку. Наши `--depth=1 -c` заметно
экономят.

**95 ГБ свободного места — пойдёт, но впритык**: при пессимистичном раскладе
останется ~15 ГБ, а `repo sync`, `make` и `ccache` любят запас. Рекомендация
≥120 ГБ. Экономия, если тесно:

```bash
# build.conf
KK_CCACHE_SIZE=5G                 # вместо 10G
KK_AOSP_DIR=/mnt/bigdisk/aosp     # вынести дерево на другой диск
KK_CCACHE_DIR=/mnt/bigdisk/ccache
```

`./build.sh --only check` печатает свободное место и ОЗУ с предупреждением,
если диска < 90 ГБ или ОЗУ < 8 ГБ. `./build.sh --status` показывает артефакты.

## Сколько нужно ОЗУ

KitKat собирается JDK 6, это гораздо скромнее современного AOSP (где просят 64 ГБ):

| ОЗУ | `-j` | Комментарий |
|---|---|---|
| 4 ГБ | `-j2` | минимум, нужен swap 4–8 ГБ |
| 8 ГБ | `-j4` | нормальная домашняя сборка |
| 16 ГБ | `-j8` | комфортно |
| 32 ГБ+ | `-j16` | без выигрыша после ~16 потоков на KitKat |

Правило: ~1–1.5 ГБ на поток плюс ~1–2 ГБ на саму Ubuntu 24.04 и docker.
Если под «95» имелось в виду 95 ГБ **ОЗУ** — более чем достаточно, узкое место
будет диск и сеть (первый `repo sync` — десятки ГБ, часы).

## Что НЕ требуется

- JDK 6 / Python 2 / 32-битные библиотеки на хосте — всё внутри образа.
- Root на телефоне для `probe` (read-only adb) и `fastboot boot`.
- Перепрошивка разделов: `build.sh` пишет только в `.cache/`, `out/`, `stock/`
  на хосте; `--boot` делает только `fastboot boot`.
