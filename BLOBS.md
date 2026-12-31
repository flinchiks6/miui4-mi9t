# Проприетарные файлы: чего нет в репозитории

В репозитории **нет** бинарных блобов, прошивок, ключей, бэкапов разделов и
собранных образов. Это сделано намеренно: они принадлежат конкретному телефону
и конкретной версии стоковой прошивки, и их нельзя перераспространять.
`.gitignore` блокирует `out/`, `backup/`, `blobs/`, `stock/`, `*.img`, `*.ko`,
`*.bin`, `*.fw`, `*.mbn`, `*.elf` (кроме текстовых исходников).

## Откуда брать

Всё с **вашего** Mi 9T, со стоковой прошивки, на которой сейчас работает телефон:

- `adb pull` из работающей системы (root не обязателен для `/vendor/firmware`,
  `/vendor/lib`, `/system/etc`),
- распакованный fastboot-архив MIUI (`images/` + `super.img` → `lpunpack`),
- `dd` только для чтения: `adb shell dd if=/dev/block/bootdevice/by-name/<name>`.

Перед любым `dd`/`fastboot flash`: полный бэкап `efs`, `persist`, `modem`,
`bluetooth`, `dsp`, `cust`, `super`, `userdata`, `metadata`, `boot`, `dtbo`,
`vbmeta*`. **Бэкапы не класть в git.**

## Что нужно (группы, не точные пути)

| Группа | Зачем | Ожидаемые файлы |
|---|---|---|
| Ядро и DT | `tools/mkboot.sh` кладёт стоковый kernel в boot.img | `boot.img` → `kernel` (`Image.gz-dtb`), `dtbo.img`, `vendor_boot` (если есть) |
| Модули ядра | kkshim грузит их до старта KitKat | `/vendor/lib/modules/*`, `modules.dep`, `modules.softdep`, `modules.load*`, `modules.options`, `modules.blocklist`, `/vendor_dlkm/lib/modules/*` |
| Adreno 618 GLES (32-бит) | цель «ускорение GPU» | `vendor/lib/egl/libEGL_adreno.so`, `libGLESv2_adreno.so`, `libGLESv1_CM_adreno.so`, `eglSubDriverAndroid.so`, `libgsl.so`, `libadreno_utils.so`, `libllvm-glnext.so`, `libllvm-qcom.so`, `libq3dtools_adreno.so`, VNDK `libc++.so` |
| GPU firmware | KGSL/GMU loader | `a618_gmu.bin`, `a630_sqe.fw`, `a615_zap.{b00,b01,b02,elf,mdt}` |
| WLAN | qca_cld3 + cnss | `WCNSS_qcom_cfg.ini`, board data (`bd*.bin`/`*.elf`), `amss*.bin`, `m3.bin`, `Data*.msc`, `regdb*.bin`, `cnss-daemon`, `qca_cld3_*.ko` |
| Тач | Goodix GT9886 | `goodix_gt9886_limit_f10_*.tporder`, `xiaomi_touch.ko`, `goodix_core`-подобный модуль |
| Аудио | HAL/прошивки | `tfa98xx.cnt`, ACDB, mixer paths (`mixer_paths_idp.xml`), audio HAL и его зависимости (64-бит) |
| Модем / RIL | SIM, LTE, данные | раздел `modem` (`NON-HLOS`, `*.jsn`, `*.mbn`), `ipa_fws.*`, `netmgrd`, `rmt_storage`, `tftp_server`, `libqmi*`, `libqrtr` |
| Сенсоры | акселерометр/свет/ proximity | `sensors.qti`, `sensors.ssc.so`, `hals.conf`, `sensors/config/*.json`, `sscrpcd` |
| Bluetooth | стек | `bt_firmware` раздел, `libbt-vendor`, QCA HSP-прошивки |
| Стоковое дерево для chroot | 64-битные демоны | `/vendor`, `/product`, `/system_ext` только для чтения, `ld.config.txt`, linker config |
| Ключи подписи | подпись MIUI-зипа | свои `testkey`, не из репозитория |

## Куда класть локально

```
backup/            # дампы разделов, НЕ в git
stock/             # распакованный сток: kernel, dtbo, vendor tree, firmware
blobs/             # отобранные блобы для device tree
out/               # результаты сборок (boot.img, ramdisk, probe)
```

`tools/mkboot.sh` ожидает `stock/boot/kernel` (можно переопределить `KK_KERNEL`),
`tools/probe-device.sh` пишет в `out/probe/`, `device/xiaomi/davinci/shim/davinci_board.h`
содержит константы, которые **обязательно** сверить с `out/probe/` перед сборкой.

## Лицензионное замечание

MIUI V5 — проприетарная прошивка Xiaomi; распространяется только через
MiCode patchrom (smali-патчи к самостоятельно собранному AOSP). Готовые образы
с MIUI, стоковые блобы Xiaomi/Qualcomm и бэкапы с IMEI в этот репозиторий
не попадают.
