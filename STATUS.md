# Статус

**Ветка:** `arena/f132a48a-miui4-mi9t` · **Фаза:** P0 (разведка + каркас) завершена, P1 (сборка AOSP 4.4.4) не запускалась.
**Последнее обновление:** 2026-12-31.

## Что уже сделано

- [x] Расшифрован скриншот 4PDA: цель — MIUI V5 / Android 4.4.3, порт с Xiaomi Mi 3W,
      авторы 干诺 & voxelsy, показано на Mi 9T Pro 6/128, «Что работает: ускорение GPU».
- [x] Найден ближайший публичный прецедент: `CaoBill0522/diting-kitkat-miuiv5`
      (32-битный AOSP 4.4.4 + MIUI V5 на стоковом GKI 5.10, SM8475). Изучены
      `PLAN.md`, `STATUS.md`, `BLOBS.md`, 18 патчей, device tree, shim-ы и скрипты.
- [x] Разведка по железу `davinci`: ядро 4.14 (`LineageOS/android_kernel_xiaomi_sm6150`),
      `CONFIG_COMPAT=y`, `CONFIG_DEVTMPFS=y`, `CONFIG_ION=y` (не dma-buf heaps),
      `CONFIG_ANDROID_BINDERFS=y`, `CONFIG_QCOM_KGSL=y`, `CONFIG_DRM_SDE`, `CONFIG_QRTR=y`;
      дерево `LineageOS/android_device_xiaomi_davinci` + `sm6150-common`.
      Сводка и выводы: [HARDWARE.md](HARDWARE.md).
- [x] Выбрана архитектура (см. [PLAN.md](PLAN.md)): стоковое ядро 4.14, 32-битный
      AOSP 4.4.4, arm64 `/init` shim, MIUI V5 через MiCode patchrom `kitkat`.
- [x] Каркас репозитория: документация, device tree, shim-ы, сборщик boot.img,
      probe-скрипт, Dockerfile, `kk.sh`, патчи с паспортом применимости.
- [x] **Единый `build.sh`**: все 8 стадий сборки одним вызовом, `build.conf`,
      `--dry-run`/`--only`/`--from`/`--skip`/`--status`, `--install-ndk`, `--boot`
      (только `fastboot boot`, без прошивки), отчёт с SHA256. CI гоняет
      `./build.sh --dry-run`.
- [x] Адаптация под **Ubuntu 24.04**: хостовый `repo` (Python 3.12) + bind mount'ы
      вместо named volume, apt Trusty = archive.ubuntu.com GA + ESM-infra
      (old-releases убрал 14.04), настраиваемый лимит ccache (10G), проверка
      диска/ОЗУ и доступности apt-зеркал на стадии `env`/в CI. Смета: [HOST-REQUIREMENTS.md](docs/HOST-REQUIREMENTS.md).
- [x] **CachyOS / Arch**: `setup-cachyos.sh` (pacman, docker.service, btrfs CoW,
      adb/fastboot через `android-tools`), distro-подсказки в `build.sh`,
      [CACHYOS.md](docs/CACHYOS.md), `--check` для проверки без изменений.
      По умолчанию `pacman -S --needed` без `-y`/`-u`, чтобы не обновлять 1003
      системных пакетов; `--full-upgrade` / `--sync-db` — явные opt-in флаги.

## Что НЕ сделано (честно)

- [ ] Не собран ни один бинарник: нет AOSP-дерева, нет NDK, нет стоковых блобов,
      нет `boot.img`, нет MIUI-зипа. **Прошивать нечего.**
- [ ] Не проверено на реальном устройстве: все выводы о разделах, смещениях в `super`,
      списках модулей и именах прошивок сделаны по открытым исходникам, а не по вашему
      конкретному экземпляру Mi 9T (прошивка/регион/слот влияют на раскладку).
- [ ] Не реализованы `gralloc.davinci` (DRM/KGSL/ION), HAL-ы аудио/сенсоров/RIL/камеры,
      мост к стоковым 64-битным демонам (аналог `kkagmd`), USB gadget, Wi-Fi bring-up.
- [ ] Patchrom-merge MIUI V5 не запускался (нужна сборка `stockrom.zip`).

## Следующие шаги (порядок важен)

1. `cp build.conf.example build.conf`, указать `KK_NDK_DIR` (или
   `./build.sh --install-ndk`) и положить стоковое ядро в `stock/boot/kernel`.
   Затем `./build.sh --dry-run` и `./build.sh`.
   Разведка (`./tools/probe-device.sh`, стадия `probe`) на Mi 9T → `out/probe/`: точная карта разделов,
   `lpdump`/LP-метаданные `super`, `/proc/cmdline`, список модулей, firmware, getprop.
   **Это первый шаг, который требует телефон.**
2. Записать измеренные значения в `device/xiaomi/davinci/shim/davinci_board.h`
   (`SUPER_SECTORS`, `KKSYS_START`, `KKSYS_LEN`, имя раздела под `/data`).
3. Собрать AOSP 4.4.4 в контейнере с патчами из [patches/](patches/).
4. Собрать shim-ы NDK, собрать `kk-davinci.img`, **только** `fastboot boot`,
   снять `/dev/kmsg` и добиться `adb shell`.
5. Экран + тач + `libGLES_android` (софтверный рендер как контрольная точка),
   затем 32-битные стоковые `libEGL_adreno.so`/`libgsl.so` → «ускорение GPU».
6. MIUI V5 (patchrom) → первый запуск «欢迎使用 MIUI» как на скриншоте.
7. Уже потом: Wi-Fi, звук, сенсоры, RIL/LTE, камера, GPS, NFC, отпечаток, моторчик камеры.

## Чек-лист по железу (результат, к которому идём)

| Подсистема | Состояние | Комментарий |
|---|---|---|
| Boot (`fastboot boot`) | ⬜ | обратимый способ теста |
| 32-битный KitKat init | ⬜ | `CONFIG_COMPAT=y` — должно заработать |
| Binder | ⬜ | нужен 64-битный UAPI (патчи 0002/0003) + binderfs |
| Дисплей / тач | ⬜ | `msm_drm`/SDE + goodix GT9886 / xiaomi_touch |
| GPU (Adreno 618, hw) | ⬜ | **цель из скриншота**; `a618_gmu.bin`, `a630_sqe.fw`, `a615_zap.*` |
| Wi-Fi / BT | ⬜ | qca_cld3 + `/dev/wlan`, cnss-daemon |
| Звук / вибро / фонарик | ⬜ | стоковый audio HAL / legacy HAL KitKat |
| SIM / LTE / данные | ⬜ | QMI поверх QRTR, rild + `libkkril` |
| Камера / GPS / NFC / FOD / мотор | ⬜ | явно вне минимальной цели |

Легенда: ✅ работает · 🟡 частично · ⬜ не начиналось.
