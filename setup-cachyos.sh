#!/bin/bash
# setup-cachyos.sh — подготовка CachyOS (Arch-база) к ./build.sh.
#
#   ./setup-cachyos.sh --check    # показать, что будет поставлено, без изменений
#   ./setup-cachyos.sh            # поставить ТОЛЬКО недостающие пакеты (без -Syu)
#   ./setup-cachyos.sh -y         # без подтверждений pacman
#   ./setup-cachyos.sh --full-upgrade  # явный pacman -Syu (обновит все 1003 пакета)
#   ./setup-cachyos.sh --sync-db       # pacman -Sy (риск partial upgrade, не рекомендуем)
#
# Ставит: docker docker-buildx git curl python zip gzip unzip repo
#         android-tools android-udev; включает docker.service; добавляет
# пользователя в группу docker; для btrfs отключает CoW на .cache/aosp и
# .cache/ccache (иначе дерево AOSP на 30+ ГБ раздувается от рефлинков).
# По умолчанию `pacman -S --needed`: БЕЗ обновления базы (-y) и БЕЗ апгрейда
# системы (-u), т.е. 1003 ожидающих обновления пакета не трогаются.
# НЕ запускает сборку и НЕ трогает телефон.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK=0; NOCONFIRM=(); MODE=install
for a in "$@"; do
    case "$a" in
        --check|--plan|--dry-run) CHECK=1 ;;
        --full-upgrade|-u) MODE=full ;;
        --sync-db) MODE=sync ;;
        -y|--yes) NOCONFIRM=(--noconfirm) ;;
        -h|--help) awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0 ;;
        *) echo "неизвестный аргумент: $a" >&2; exit 2 ;;
    esac
done

# ---- только Arch-подобные системы -------------------------------------------
ID=""; ID_LIKE=""; PRETTY="?"
OS_RELEASE="${KK_OS_RELEASE:-/etc/os-release}"   # переопределить для тестов/CI
if [ -f "$OS_RELEASE" ]; then
    # shellcheck disable=SC1090
    . "$OS_RELEASE"
    ID="${ID:-}"; ID_LIKE="${ID_LIKE:-}"; PRETTY="${PRETTY_NAME:-?}"
fi
case " $ID $ID_LIKE " in
    *" cachyos "*|*" arch "*|*" archlinux "*) ;;
    *)
        echo "Это $PRETTY, не Arch/CachyOS — для Ubuntu см. docs/HOST-REQUIREMENTS.md."
        exit 0 ;;
esac
command -v pacman >/dev/null 2>&1 || { echo "нет pacman" >&2; exit 1; }
echo "Хост: $PRETTY (Arch-база)"

SUDO=()
[ "$(id -u)" -eq 0 ] || SUDO=(sudo)

# Команда -> пакет Arch. python3 предоставляется пакетом `python`.
declare -A PKG_OF=(
    [docker]=docker [git]=git [curl]=curl [python3]=python
    [zip]=zip [gzip]=gzip [unzip]=unzip [repo]=repo
    [adb]=android-tools [fastboot]=android-tools
)
missing_cmds=(); need=()
for c in docker git curl python3 zip gzip unzip repo adb fastboot; do
    if ! command -v "$c" >/dev/null 2>&1; then
        missing_cmds+=("$c")
        p="${PKG_OF[$c]}"
        case " ${need[*]} " in *" $p "*) ;; *) need+=("$p") ;; esac
    fi
done
# udev-правила для Mi 9T в adb/fastboot (пакет без отдельной команды).
if ! pacman -Q android-udev >/dev/null 2>&1; then need+=(android-udev); fi
# Buildx нужен для --platform=linux/amd64 на не-amd64 хосте и для BuildKit.
if ! pacman -Q docker-buildx >/dev/null 2>&1; then need+=(docker-buildx); fi

if [ ${#missing_cmds[@]} -gt 0 ]; then
    echo "Не хватает команд: ${missing_cmds[*]}"
    echo "Пакеты к установке: ${need[*]}"
else
    echo "Все команды на месте; пакеты к установке: ${need[*]:-нет}"
fi

if [ "$CHECK" = 1 ]; then
    if [ ${#need[@]} -gt 0 ]; then
        echo "Что поставил бы pacman (только цели, без установки):"
        pacman -S --needed --print-format '  %n %v' "${need[@]}" 2>/dev/null || true
    fi
    # Qu по ЛОКАЛЬНОЙ базе, без -Sy: безопасно, ничего не синхронизирует.
    pending="$(pacman -Qu 2>/dev/null | wc -l)"
    echo "Ожидают обновления в системе: $pending пакет(ов) — НЕ трогаем."
    echo "ВАЖНО: не запускайте pacman -Sy / -Syu перед установкой: после -Sy"
    echo "       локальная БД станет новой и pacman -S потянет новые библиотеки."
    echo "Режим --check: ничего не меняю."
    echo "Дальше: ./setup-cachyos.sh && ./build.sh --dry-run"
    exit 0
fi

# ---- пакеты -----------------------------------------------------------------
if [ ${#need[@]} -gt 0 ]; then
    case "$MODE" in
        full)
            echo "ВНИМАНИЕ: полное обновление системы (pacman -Syu), все ожидающие пакеты будут обновлены."
            CMD=(pacman -Syu --needed) ;;
        sync)
            echo "ВНИМАНИЕ: pacman -Sy без -u = partial upgrade (официально не поддерживается)." >&2
            echo "Новые версии пакетов могут потребовать новые библиотеки и сломать систему." >&2
            CMD=(pacman -Sy --needed) ;;
        *)
            # Без -y и -u: берём версии из ЛОКАЛЬНОЙ базы, соответствующей
            # установленной системе. Пока не запускали -Sy, это безопасно.
            CMD=(pacman -S --needed) ;;
    esac
    echo "Устанавливаю только: ${need[*]}"
    if ! "${SUDO[@]}" "${CMD[@]}" "${NOCONFIRM[@]}" "${need[@]}"; then
        echo "pacman завершился с ошибкой. Если это 404 (устаревшая локальная БД):" >&2
        echo "  1) добавьте archive-зеркало в КОНЕЦ /etc/pacman.d/mirrorlist:" >&2
        echo "     Server = https://archive.archlinux.org/.all" >&2
        echo "     (для репозитория cachyos: https://archive.cachyos.org/archive/cachyos/)" >&2
        echo "     и повторите ./setup-cachyos.sh — обновления системы не будет;" >&2
        echo "  2) либо ./setup-cachyos.sh --sync-db (риск partial upgrade);" >&2
        echo "  3) либо ./setup-cachyos.sh --full-upgrade (официальный путь, но 1003 пакета)." >&2
        echo "Подробности: docs/CACHYOS.md, раздел «Без обновления всех пакетов»." >&2
        exit 1
    fi
fi

# ---- docker daemon ----------------------------------------------------------
if ! systemctl is-active --quiet docker.service; then
    "${SUDO[@]}" systemctl enable --now docker.service
fi
if ! id -nG | tr ' ' '\n' | grep -qx docker; then
    "${SUDO[@]}" usermod -aG docker "$USER"
    echo "Добавлен в группу docker: перелогиньтесь (или newgrp docker)."
fi
if ! docker info >/dev/null 2>&1; then
    echo "ВНИМАНИЕ: docker info не проходит без sudo — перелогиньтесь, затем ./build.sh" >&2
else
    echo "docker: $(docker version --format '{{.Server.Version}}' 2>/dev/null || echo ok)"
fi

# ---- btrfs CoW --------------------------------------------------------------
mkdir -p "$HERE/.cache/aosp" "$HERE/.cache/ccache"
FS="$(stat -f -c %T "$HERE/.cache" 2>/dev/null || echo '?')"
echo "ФС: $FS"
if [ "$FS" = "btrfs" ] && command -v chattr >/dev/null 2>&1; then
    # +C действует только на пустые каталоги; не ошибка, если дерево уже есть.
    for d in "$HERE/.cache/aosp" "$HERE/.cache/ccache"; do
        chattr +C "$d" 2>/dev/null || true
    done
    echo "CoW отключён для .cache/aosp и .cache/ccache (btrfs)"
elif [ "$FS" = "btrfs" ]; then
    echo "Поставьте e2fsprogs/chattr и выполните chattr +C на .cache/aosp, .cache/ccache"
fi

echo
echo "Готово. Дальше:"
echo "  cp build.conf.example build.conf      # KK_NDK_DIR, KK_CCACHE_SIZE и т.д."
echo "  ./build.sh --dry-run && ./build.sh    # или ./build.sh --install-ndk"
echo "Подробности: docs/CACHYOS.md"
