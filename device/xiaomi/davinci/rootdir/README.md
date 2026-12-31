# rootdir конфиги

`init.davinci.rc` и `ueventd.davinci.rc` написаны под davinci (binderfs,
configfs/FFS, `/dev/dri`, `/dev/ion`, `/dev/kgsl-3d0`, `/dev/wlan`).

`audio_policy.conf`, `media_codecs.xml`, `wpa_supplicant.conf` и
`../egl.cfg` — стартовые шаблоны из diting-kitkat-miuiv5 (см. NOTICE.md).
Они **обязательно** требуют адаптации под SM6150 на фазах P3/P6:
`audio_policy.conf` описывает аудио-модули diting, `media_codecs.xml` — его же
кодеки, `egl.cfg` сейчас выбирает софтверный `libGLES_android`, и его нужно
заменить при переходе на `libEGL_adreno.so` (P4, «ускорение GPU»).
