#!/bin/bash
# Run a command in the KitKat build container with the davinci device tree
# synced in and the AOSP patches applied once. Usage:
#   ./kk.sh 'make -j12 systemimage'
set -eo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${KK_DOCKER_IMAGE:-kk-build}"
AOSP_VOLUME="${KK_AOSP_VOLUME:-aosp-kk}"
CCACHE_VOLUME="${KK_CCACHE_VOLUME:-ccache-kk}"
exec docker run --rm ${KK_NAME:+--name "$KK_NAME"} \
    -v "$AOSP_VOLUME":/srv/aosp -v "$CCACHE_VOLUME":/srv/ccache -v "$HERE":/w \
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
[ -n \"\$(ccache -s 2>/dev/null | grep 'max cache size' | grep -v '50.0 G')\" ] && ccache -M 50G >/dev/null || true
source build/envsetup.sh >/dev/null
lunch full_davinci-eng >/dev/null
$*
" 2>&1 | grep -v 'does not match the detected host platform'
