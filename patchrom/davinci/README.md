# MIUI V5 patchrom для davinci (фаза P5)

Здесь **только конфигурация** сборки MIUI V5; самого patchrom, MIUI и инструментов
в репозитории нет (см. [BLOBS.md](../../BLOBS.md)).

Порядок (после того, как собран и загружен KitKat, фазы P1–P4):

1. `repo init -u https://github.com/MiCode/patchrom.git -b kitkat`, `repo sync`
   (ветка `kitkat` использует `default.xml`: `patchrom_build`,
   `patchrom_android`, `patchrom_miui`, `patchrom_tools`), `. build/envsetup.sh`.
2. `KK_AOSP_OUT=... ./tools/mksystem.sh` → `out/miui/stockrom.zip`
   (наш собственный deodexed `/system`, `WITH_DEXPREOPT := false`).
3. Скопировать `stockrom.zip`, `makefile`, `customize_zip.sh` в
   `<patchrom>/davinci/` и запустить `make workspace`, `make firstpatch`,
   разрешить rejected-ханки (3-way smali merge), затем `make fullota`.
   Всё это автоматически делает `./build.sh` (стадия `miui`); при `*.rej`
   он остановится и попросит разрешить мерж вручную.
4. Результат `MIUI_davinci.zip` — это **не** flashable ROM для телефона:
   содержимое `/system` переносится в образ `kksystem` (хвост `super`)
   или в ramdisk по схеме из [PLAN.md](../../PLAN.md).

Известные отличия от diting: Device tree AOSP 4.4.4 здесь собран с нуля под
`sm6150`, поэтому resource-id remap (`pin_res_ids.py`, `remap_ids.py`,
`gen_r_map.py`) всё равно нужен — MIUI V5 использует нумерацию ресурсов 4.4.2,
а наш `framework-res` — свою. Инструменты для remap лежат в patchrom-воркфлоу
diting и здесь намеренно не копируются: их надо брать из актуального MiCode/patchrom.
