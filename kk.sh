#!/bin/bash
# Run a command in the KitKat build container with the davinci device tree
# synced in and the AOSP patches applied once. Usage:
#   ./kk.sh 'make -j12 systemimage'
set -eo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${KK_DOCKER_IMAGE:-kk-build}"
# На Ubuntu 24.04 деревья лежат на хосте (bind mount), чтобы repo работал
# с Python 3.12. Пустой KK_AOSP_DIR => старый режим docker volume.
AOSP_DIR="${KK_AOSP_DIR-$HERE/.cache/aosp}"
CCACHE_DIR="${KK_CCACHE_DIR-$HERE/.cache/ccache}"
CCACHE_SIZE="${KK_CCACHE_SIZE:-10G}"
[ -n "$AOSP_DIR" ] || AOSP_DIR="${KK_AOSP_VOLUME:-aosp-kk}"
[ -n "$CCACHE_DIR" ] || CCACHE_DIR="${KK_CCACHE_VOLUME:-ccache-kk}"
exec docker run --rm ${KK_NAME:+--name "$KK_NAME"} \
    -e KK_CCACHE_SIZE="$CCACHE_SIZE" \
    -v "$AOSP_DIR":/srv/aosp -v "$CCACHE_DIR":/srv/ccache -v "$HERE":/w \
    "$IMAGE" bash -c "
set -eo pipefail
mkdir -p /srv/aosp/device/xiaomi
rsync -a --delete /w/device/xiaomi/davinci/ /srv/aosp/device/xiaomi/davinci/
cd /srv/aosp
[ -d .kkpatched ] || mkdir .kkpatched
for p in /w/patches/*.patch; do
  [ -e \"\$p\" ] || continue
  n=\$(basename \"\$p\")
  proj=\$(head -1 \"\$p\" | sed -n 's/^# project: //p')
  [ -n \"\$proj\" ] || { echo \"no project header in \$n\" >&2; exit 1; }
  [ -e .kkpatched/\$n ] && continue
  (cd \"\$proj\" && git apply --whitespace=nowarn \"\$p\") && touch .kkpatched/\$n && echo applied \$n
done
ccache -M \"\$KK_CCACHE_SIZE\" >/dev/null 2>&1 || true
source build/envsetup.sh >/dev/null
lunch full_davinci-eng >/dev/null
$*
" 2>&1 | grep -v 'does not match the detected host platform'
