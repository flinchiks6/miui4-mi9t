#!/bin/bash
# build.sh — ОДНА точка входа для всей сборки MIUI V5 / Android 4.4.4 на Mi 9T (davinci).
#
#   ./build.sh                    # всё: check probe env aosp native boot miui package
#   ./build.sh --dry-run          # только показать команды (ничего не запускать)
#   ./build.sh --only boot        # только одна стадия
#   ./build.sh --from native      # с указанной стадии до конца
#   ./build.sh --skip miui        # пропустить стадию
#   ./build.sh -j 16 --boot       # 16 потоков и fastboot boot в конце (НЕ flash!)
#   ./build.sh --status           # что уже собрано
#
# Стадии:
#   check   — есть ли docker/git/python3/zip/curl, NDK, стоковое ядро
#   probe   — read-only разведка телефона через adb (если телефон подключён)
#   env     — docker-образ kk-build (Ubuntu 14.04 + JDK6 + repo), volume'ы
#   aosp    — repo init/sync android-4.4.4_r2, патчи, make systemimage bootimage
#   native  — статические arm64 shim-ы (kkshim, kkdm, kkchroot, kklogd) через NDK
#   boot    — экспорт root/system из volume, сборка out/boot/kk-davinci.img
#   miui    — MiCode patchrom kitkat: stockrom.zip → firstpatch → fullota
#   package — отчёт, контрольные суммы, опционально fastboot boot
#
# Настройки: переменные окружения или файл ./build.conf (см. build.conf.example).
# Скрипт НЕ прошивает разделы и НЕ трогает EFS/persist/super/userdata.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

STAGES=(check probe env aosp native boot miui package)
CURRENT_STAGE="(init)"

# ---- настройки по умолчанию -------------------------------------------------
KK_DOCKER_IMAGE="${KK_DOCKER_IMAGE:-kk-build}"
KK_AOSP_VOLUME="${KK_AOSP_VOLUME:-aosp-kk}"
KK_CCACHE_VOLUME="${KK_CCACHE_VOLUME:-ccache-kk}"
KK_AOSP_BRANCH="${KK_AOSP_BRANCH:-android-4.4.4_r2}"
KK_PATCHROM_BRANCH="${KK_PATCHROM_BRANCH:-kitkat}"
KK_AOSP_MANIFEST="${KK_AOSP_MANIFEST:-https://android.googlesource.com/platform/manifest}"
KK_PATCHROM_MANIFEST="${KK_PATCHROM_MANIFEST:-https://github.com/MiCode/patchrom.git}"
KK_NDK_DIR="${KK_NDK_DIR:-}"
KK_KERNEL="${KK_KERNEL:-$HERE/stock/boot/kernel}"
KK_IMG="${KK_IMG:-kk-davinci.img}"
KK_CMDLINE="${KK_CMDLINE:-}"
KK_ADB_SERIAL="${KK_ADB_SERIAL:-}"
JOBS="${KK_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}"

CONFIG="$HERE/build.conf"
DRY=0; BOOT=0; VERBOSE=0; REQUIRE_DEVICE=0; INSTALL_NDK=0; JOBS_CLI=0
FROM=""; ONLY=""; SKIPS=""

usage() { awk 'NR==1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"; }

die() { echo "ОШИБКА: $*" >&2; exit 1; }
note() { printf '\033[1;36m[%s]\033[0m %s\n' "$CURRENT_STAGE" "$*"; }
warn() { printf '\033[1;33mПРЕДУПРЕЖДЕНИЕ:\033[0m %s\n' "$*" >&2; }

run() {
    printf '\033[1;34m  >\033[0m'; printf ' %q' "$@"; echo
    [ "$DRY" = 1 ] && return 0
    "$@"
}

# Запуск shell-скрипта внутри сборочного контейнера. Общие volume'ы и
# переменные передаются явно, чтобы скрипт не зависел от shell-кавычек.
dsh() {
    local desc="$1" script="$2"
    note "$desc"
    if [ "$DRY" = 1 ]; then
        printf '%s\n' "$script" | sed 's/^/    | /'
        return 0
    fi
    docker run --rm \
        -e KK_JOBS="$JOBS" \
        -e KK_AOSP_BRANCH="$KK_AOSP_BRANCH" \
        -e KK_AOSP_MANIFEST="$KK_AOSP_MANIFEST" \
        -e KK_PATCHROM_BRANCH="$KK_PATCHROM_BRANCH" \
        -e KK_PATCHROM_MANIFEST="$KK_PATCHROM_MANIFEST" \
        -v "$KK_AOSP_VOLUME:/srv/aosp" \
        -v "$KK_CCACHE_VOLUME:/srv/ccache" \
        -v "$HERE:/w" \
        "$KK_DOCKER_IMAGE" bash -euc "$script"
}

# ---- разбор аргументов ------------------------------------------------------
while [ $# -gt 0 ]; do
    case "$1" in
        -n|--dry-run)      DRY=1 ;;
        -j|--jobs)         [ $# -ge 2 ] || die "-j нужен аргумент"; JOBS="$2"; JOBS_CLI=1; shift ;;
        -j*)               JOBS="${1#-j}"; JOBS_CLI=1 ;;
        --boot)            BOOT=1 ;;
        --verbose|-v)      VERBOSE=1 ;;
        --config)          [ $# -ge 2 ] || die "--config нужен путь"; CONFIG="$2"; shift ;;
        --install-ndk)     INSTALL_NDK=1 ;;
        --require-device)  REQUIRE_DEVICE=1 ;;
        --only|--stage)    [ $# -ge 2 ] || die "--only нужна стадия"; ONLY="$2"; shift ;;
        --from)            [ $# -ge 2 ] || die "--from нужна стадия"; FROM="$2"; shift ;;
        --skip)            [ $# -ge 2 ] || die "--skip нужна стадия"; SKIPS="$SKIPS $2"; shift ;;
        --status)          ONLY="__status" ;;
        -h|--help)         usage; exit 0 ;;
        -*)                die "неизвестный флаг: $1 (см. --help)" ;;
        *)                 ONLY="$1" ;;
    esac
    shift
done

# config подключается ПОСЛЕ аргументов, но до вычисления стадий; переменные
# окружения имеют приоритет, если в config они заданы через :- (см. example).
if [ -f "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
    note "конфиг: $CONFIG"
fi
# -j из командной строки имеет приоритет над config; иначе KK_JOBS из config.
if [ "$JOBS_CLI" = 0 ] && [ -n "${KK_JOBS:-}" ]; then
    JOBS="$KK_JOBS"
fi

valid_stage() {
    local s
    for s in "${STAGES[@]}"; do [ "$s" = "$1" ] && return 0; done
    return 1
}

if [ "$ONLY" = "__status" ]; then
    echo "Артефакты ($HERE):"
    for f in out/probe/partitions.txt out/aosp/target/product/davinci/system/build.prop \
             out/boot/native/kkshim out/boot/kk-davinci.img \
             out/miui/stockrom.zip out/miui/MIUI_davinci.zip out/BUILD-REPORT.md; do
        if [ -e "$f" ]; then printf '  [есть] %-58s %s\n' "$f" "$(du -h "$f" | cut -f1)"
        else printf '  [ нет] %s\n' "$f"; fi
    done
    exit 0
fi
if [ -n "$ONLY" ] && ! valid_stage "$ONLY"; then
    die "нет такой стадии: $ONLY (${STAGES[*]})"
fi
if [ -n "$FROM" ] && ! valid_stage "$FROM"; then
    die "нет такой стадии: $FROM"
fi
for s in $SKIPS; do
    valid_stage "$s" || die "нет такой стадии: $s"
done

START=0
if [ -n "$ONLY" ]; then :; elif [ -n "$FROM" ]; then
    for i in "${!STAGES[@]}"; do [ "${STAGES[$i]}" = "$FROM" ] && START=$i; done
fi

trap 'echo "Сборка прервана на стадии: $CURRENT_STAGE" >&2' ERR

# ---- стадии -----------------------------------------------------------------

stage_check() {
    CURRENT_STAGE=check
    note "проверка окружения"
    local missing=()
    for c in docker git python3 zip gzip curl bash; do
        command -v "$c" >/dev/null 2>&1 || missing+=("$c")
    done
    if [ ${#missing[@]} -gt 0 ]; then
        if [ "$DRY" = 1 ]; then warn "не хватает утилит (для dry-run не критично): ${missing[*]}"
        else die "не хватает утилит: ${missing[*]}"; fi
    fi
    if [ "$DRY" = 0 ]; then
        docker info >/dev/null 2>&1 || die "docker daemon не запущен (или нет прав): docker info"
    fi
    echo "    хост: $(uname -srm), потоков: $JOBS, образ: $KK_DOCKER_IMAGE"
    echo "    AOSP: $KK_AOSP_BRANCH, patchrom: $KK_PATCHROM_BRANCH"
    # НУЖНО с телефона (см. BLOBS.md). Для dry-run и CI это не ошибка.
    if [ ! -f "$KK_KERNEL" ]; then
        warn "нет стокового ядра $KK_KERNEL"
        echo "      распакуйте boot.img стоковой прошивки в stock/boot/kernel (BLOBS.md)"
    else
        echo "    ядро: $KK_KERNEL ($(stat -c %s "$KK_KERNEL") байт)"
    fi
    if [ -z "$KK_NDK_DIR" ]; then
        for d in "${ANDROID_NDK_HOME:-}" "${ANDROID_HOME:-}/ndk"/* "$HOME/Android/Sdk/ndk"/* \
                 /opt/android-ndk*; do
            [ -n "$d" ] || continue
            if [ -x "$d/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang" ]; then
                KK_NDK_DIR="$d/toolchains/llvm/prebuilt/linux-x86_64/bin"
                break
            elif [ -x "$d/aarch64-linux-android24-clang" ]; then
                KK_NDK_DIR="$d"
                break
            fi
        done
    fi
    if [ -n "$KK_NDK_DIR" ] && [ -x "$KK_NDK_DIR/aarch64-linux-android24-clang" ]; then
        echo "    NDK: $KK_NDK_DIR"
    elif [ "$INSTALL_NDK" = 1 ]; then
        local ndk="$HERE/.cache/ndk"
        note "установка NDK r25c в .cache/ (по --install-ndk)"
        if [ ! -x "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang" ]; then
            run mkdir -p "$HERE/.cache"
            run curl -fL --retry 3 -o "$HERE/.cache/android-ndk-r25c-linux.zip" \
                https://dl.google.com/android/repository/android-ndk-r25c-linux.zip
            run unzip -q -o "$HERE/.cache/android-ndk-r25c-linux.zip" -d "$HERE/.cache"
            [ -d "$HERE/.cache/android-ndk-r25c" ] && run mv "$HERE/.cache/android-ndk-r25c" "$ndk"
        fi
        KK_NDK_DIR="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin"
    else
        warn "NDK не найден: задайте KK_NDK_DIR=/.../toolchains/llvm/prebuilt/linux-x86_64/bin"
        echo "      либо ./build.sh --install-ndk (скачает NDK r25c в .cache/)"
    fi
    if ! command -v adb >/dev/null 2>&1; then
        if [ "$DRY" = 1 ]; then
            echo "    (в реальном прогоне без adb стадия probe пропускается)"
        else
            warn "adb не найден — стадия probe будет пропущена"
        fi
    fi
    note "проверка завершена"
}

stage_probe() {
    CURRENT_STAGE=probe
    note "read-only разведка Mi 9T"
    if ! command -v adb >/dev/null 2>&1; then
        if [ "$DRY" = 1 ]; then
            run "$HERE/tools/probe-device.sh" ${KK_ADB_SERIAL:+"$KK_ADB_SERIAL"}
            return 0
        fi
        warn "adb не найден, пропускаем probe"
        return 0
    fi
    if [ "$DRY" = 0 ]; then
        if [ -n "$KK_ADB_SERIAL" ]; then
            adb -s "$KK_ADB_SERIAL" get-state >/dev/null 2>&1 || {
                [ "$REQUIRE_DEVICE" = 1 ] && die "устройство $KK_ADB_SERIAL не отвечает"
                warn "телефон не подключён, пропускаем probe"; return 0; }
        else
            adb get-state >/dev/null 2>&1 || {
                [ "$REQUIRE_DEVICE" = 1 ] && die "телефон не подключён"
                warn "телефон не подключён, пропускаем probe"; return 0; }
        fi
    fi
    run "$HERE/tools/probe-device.sh" ${KK_ADB_SERIAL:+"$KK_ADB_SERIAL"}
    [ "$DRY" = 1 ] || {
        echo "    карта разделов: out/probe/partitions.txt"
        echo "    СВЕРЬТЕ device/xiaomi/davinci/shim/davinci_board.h с out/probe/lpdump.txt"
    }
}

stage_env() {
    CURRENT_STAGE=env
    note "docker-образ и volume'ы"
    run docker build -t "$KK_DOCKER_IMAGE" -f "$HERE/docker/Dockerfile.build" "$HERE/docker"
    run docker volume create "$KK_AOSP_VOLUME"
    run docker volume create "$KK_CCACHE_VOLUME"
}

stage_aosp() {
    CURRENT_STAGE=aosp
    note "repo init/sync AOSP $KK_AOSP_BRANCH + патчи + make"
    dsh "синхронизация AOSP в volume $KK_AOSP_VOLUME" '
set -e
git config --global user.name "KitKat Builder"
git config --global user.email "builder@localhost"
cd /srv/aosp
if [ ! -d .repo ]; then
    repo init -u "$KK_AOSP_MANIFEST" -b "$KK_AOSP_BRANCH" --depth=1
fi
repo sync -c -j"$KK_JOBS" --no-tags --no-clone-bundle
echo "AOSP tree ready: $(ls -d .repo/manifests >/dev/null && echo yes)"
'
    # kk.sh: синхронизирует device tree, применяет 18 патчей один раз, lunch,
    # затем make. bootimage нужен, чтобы появился out/target/product/*/root.
    run env KK_DOCKER_IMAGE="$KK_DOCKER_IMAGE" KK_AOSP_VOLUME="$KK_AOSP_VOLUME" \
        KK_CCACHE_VOLUME="$KK_CCACHE_VOLUME" \
        "$HERE/kk.sh" "make -j$JOBS systemimage bootimage"
}

stage_native() {
    CURRENT_STAGE=native
    note "статические arm64 shim-ы (NDK)"
    if [ "$DRY" = 1 ]; then
        run env NDK_DIR="${KK_NDK_DIR:-<KK_NDK_DIR>}" "$HERE/tools/build-native.sh"
        return 0
    fi
    [ -n "$KK_NDK_DIR" ] || die "укажите KK_NDK_DIR или --install-ndk"
    [ -x "$KK_NDK_DIR/aarch64-linux-android24-clang" ] || \
        die "нет clang: $KK_NDK_DIR/aarch64-linux-android24-clang"
    run env NDK_DIR="$KK_NDK_DIR" "$HERE/tools/build-native.sh"
}

stage_boot() {
    CURRENT_STAGE=boot
    note "экспорт root/system из AOSP volume и сборка boot.img"
    dsh "копирование /root и /system на хост" '
set -e
O=/srv/aosp/out/target/product/davinci
D=/w/out/aosp/target/product/davinci
[ -d "$O/root" ] || { echo "нет $O/root: сначала стадия aosp" >&2; exit 1; }
[ -d "$O/system" ] || { echo "нет $O/system: сначала стадия aosp" >&2; exit 1; }
mkdir -p "$D"
rm -rf "$D/root" "$D/system"
cp -a "$O/root" "$D/root"
cp -a "$O/system" "$D/system"
echo "exported $(du -sh "$D" | cut -f1)"
'
    [ "$DRY" = 1 ] || [ -f "$KK_KERNEL" ] || die "нет стокового ядра $KK_KERNEL (BLOBS.md)"
    run env KK_AOSP_OUT="$HERE/out/aosp/target/product/davinci" \
        KK_KERNEL="$KK_KERNEL" KK_NATIVE="$HERE/out/boot/native" \
        KK_IMG="$KK_IMG" KK_CMDLINE="$KK_CMDLINE" \
        "$HERE/tools/mkboot.sh"
}

stage_miui() {
    CURRENT_STAGE=miui
    note "stockrom.zip из нашего /system"
    if [ "$DRY" = 0 ]; then
        [ -d "$HERE/out/aosp/target/product/davinci/system" ] || \
            die "сначала стадия boot (экспорт AOSP /system)"
    fi
    run env KK_AOSP_OUT="$HERE/out/aosp/target/product/davinci" "$HERE/tools/mksystem.sh"
    dsh "MiCode patchrom $KK_PATCHROM_BRANCH: workspace → firstpatch → fullota" '
set -e
git config --global user.name "KitKat Builder"
git config --global user.email "builder@localhost"
P=/w/out/patchrom
mkdir -p "$P" /w/out/miui
cd "$P"
if [ ! -d .repo ]; then
    repo init -u "$KK_PATCHROM_MANIFEST" -b "$KK_PATCHROM_BRANCH"
fi
repo sync -c -j"$KK_JOBS" --no-tags
. build/envsetup.sh
mkdir -p davinci
cp /w/patchrom/davinci/makefile /w/patchrom/davinci/customize_zip.sh davinci/
cp /w/out/miui/stockrom.zip davinci/
cd davinci
[ -f .kk_workspace ] || { make workspace; touch .kk_workspace; }
if [ ! -f .kk_firstpatch ]; then
    make firstpatch || true
    if find . -name "*.rej" -print -quit | grep -q .; then
        echo "ЕСТЬ REJECTED-ХАНКИ: разрешите merge в $P/davinci, затем ./build.sh --only miui" >&2
        find . -name "*.rej" | head -30 >&2
        exit 3
    fi
    touch .kk_firstpatch
fi
make fullota
for z in out/fullota.zip out/MIUI_davinci.zip; do
    [ ! -f "$z" ] || cp "$z" /w/out/miui/
done
echo "MIUI zip ready"
'
}

stage_package() {
    CURRENT_STAGE=package
    note "итоги сборки"
    local img="$HERE/out/boot/$KK_IMG"
    if [ "$DRY" = 1 ]; then
        echo "    (dry-run) отчёт и контрольные суммы не пишутся"
    else
        [ -f "$img" ] || die "нет $img (стадия boot)"
        local report="$HERE/out/BUILD-REPORT.md"
        {
            echo "# Результат сборки ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
            echo
            echo "| Артефакт | Размер | SHA256 |"
            echo "|---|---|---|"
            for f in "$img" "$HERE/out/miui/stockrom.zip" \
                     "$HERE/out/miui/MIUI_davinci.zip" "$HERE/out/miui/fullota.zip"; do
                [ -f "$f" ] || continue
                printf '| %s | %s | `%s` |\n' "${f#$HERE/}" \
                    "$(stat -c %s "$f")" "$(sha256sum "$f" | cut -d' ' -f1)"
            done
            echo
            echo "Ядро: $KK_KERNEL · AOSP: $KK_AOSP_BRANCH · patchrom: $KK_PATCHROM_BRANCH"
            echo
            echo "Тест ТОЛЬКО: \`fastboot boot out/boot/$KK_IMG\` (не flash)."
        } > "$report"
        cat "$report"
    fi
    if [ "$BOOT" = 1 ]; then
        command -v fastboot >/dev/null 2>&1 || die "нет fastboot"
        [ "$DRY" = 1 ] || fastboot devices | grep -q . || die "нет устройства в fastboot"
        run fastboot boot "$img"
        echo "    НИЧЕГО не прошито: перезагрузка вернёт стоковую систему"
    fi
}

# ---- прогон -----------------------------------------------------------------
SELECTED=()
for i in "${!STAGES[@]}"; do
    s="${STAGES[$i]}"
    [ -n "$ONLY" ] && [ "$s" != "$ONLY" ] && continue
    [ -z "$ONLY" ] && [ "$i" -lt "$START" ] && continue
    case " $SKIPS " in *" $s "*) continue ;; esac
    SELECTED+=("$s")
done
[ ${#SELECTED[@]} -gt 0 ] || die "не выбрано ни одной стадии"

echo "=== MIUI V5 / KitKat 4.4.4 → davinci ==="
echo "    стадии: ${SELECTED[*]}"
[ "$DRY" = 1 ] && echo "    РЕЖИМ DRY-RUN: команды только печатаются"
echo

for s in "${SELECTED[@]}"; do
    echo "────────────────────────────────────────────────────────────"
    "stage_$s"
done

echo "────────────────────────────────────────────────────────────"
echo "ГОТОВО: ${SELECTED[*]}"
echo "Дальше: ./build.sh --status · fastboot boot out/boot/$KK_IMG"
