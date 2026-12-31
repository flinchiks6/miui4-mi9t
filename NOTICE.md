# Атрибуция и лицензии

Небольшой набор файлов в этом репозитории — адаптация/копия наработок других
проектов. Всё, что написано здесь с нуля, распространяется на тех же условиях,
что и сам репозиторий; заимствованное перечислено ниже.

## CaoBill0522/diting-kitkat-miuiv5

https://github.com/CaoBill0522/diting-kitkat-miuiv5 — референсная реализация
«32-битный KitKat на современном Snapdragon». Оттуда:

- `patches/*.patch` — все 18 патчей (патчи к деревьям AOSP, Apache-2.0);
  см. [patches/README.md](patches/README.md).
- `device/xiaomi/davinci/shim/kkdm.c`, `kkchroot.c`, `kklogd.c` — общие
  вспомогательные утилиты без привязки к diting (небольшие правки в комментариях).
- `tools/mkcpio.py` — генератор newc cpio.
- `device/xiaomi/davinci/rootdir/{wpa_supplicant.conf,audio_policy.conf,media_codecs.xml}`
  и `device/xiaomi/davinci/egl.cfg` — стартовые конфиги, требующие адаптации под davinci.
- Архитектура (`kkshim`, super-tail `dm-linear`, dead-man switch, patchrom-merge)
  описана в [PLAN.md](PLAN.md) со ссылкой на оригинал.

В репозитории diting нет файла LICENSE; код там — патчи и обвязка вокруг
AOSP (Apache License 2.0). Если правообладатель уточнит условия, этот раздел
будет обновлён.

## AOSP / Android Open Source Project

`device/xiaomi/davinci/*.mk`, `init*.rc`, конфиги и патчи относятся к деревьям
AOSP 4.4.4 (Apache License 2.0). https://source.android.com/docs/setup/about/license

## LineageOS / xiaomi-sm6150

Факты о конфигурации ядра и разделов в [HARDWARE.md](HARDWARE.md) получены из
`LineageOS/android_kernel_xiaomi_sm6150` (GPL-2.0),
`LineageOS/android_device_xiaomi_davinci`, `..._sm6150-common` и
`flinchiks6/twrp_device_xiaomi_davinci` (Apache-2.0). Исходный код этих проектов
в данный репозиторий не копировался, только цитируются значения конфигов.

`tools/mkbootimg.py` и `tools/gki/generate_gki_certificate.py` — копии
Apache-2.0 утилит из `LineageOS/android_system_tools_mkbootimg`, нужны для
локальной сборки boot.img (header v1) без Android build system.

## MiCode/patchrom

MIUI V5 ставится методом https://github.com/MiCode/patchrom; сам MIUI и любые
проприетарные файлы Xiaomi/Qualcomm в репозиторий не включаются
(см. [BLOBS.md](BLOBS.md)).

## Скриншот 4PDA

Скриншот темы «Siski tests» использован только как постановка задачи (распознанный
текст: «MIUI V5 / Android 4.4.3», «Порт с Xiaomi Mi 3W», авторы 干诺 & voxelsy,
«Что работает: ускорение GPU»). Изображение в репозиторий не включено.
