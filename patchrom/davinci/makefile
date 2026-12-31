# MIUI V5 (MiCode patchrom, kitkat branch) for the AOSP 4.4.4 davinci port.
# Lives at <patchrom workspace>/davinci; stockrom.zip comes from tools/mksystem.sh.
# See README.md in this directory for the exact workflow (phase P5).

local-zip-file     := stockrom.zip
local-out-zip-file := MIUI_davinci.zip
local-density      := XXHDPI

# AOSP apps MIUI does not replace; no MIUI Updater (no OTA/account services).
local-phone-apps := Bluetooth CertInstaller DocumentsUI HTMLViewer KeyChain \
                    LatinIME PinyinIME PacProcessor PrintSpooler \
                    UserDictionaryProvider Camera2 BasicDreams
local-phone-priv-apps := BackupRestoreConfirmation DefaultContainerService \
                    ExternalStorageProvider InputDevices ProxyHandler \
                    SharedStorageBackup Shell MusicFX WallpaperCropper

# Chinese-market / account-dependent MIUI services: leave out.
local-miui-removed-apps := GameCenter GameCenterSDKService O2O SuperMarket \
                    PaymentService Updater MiLinkService VoiceAssist \
                    BaiduNetworkLocation

local-modified-apps :=
local-modified-jars :=
local-miui-modified-apps :=

local-pre-zip := local-pre-zip-misc

include $(PORT_BUILD)/porting.mk

# Device fixups on out/ZIP before it is packed.
local-pre-zip-misc:
	@echo ">>> davinci fixups"
	$(hide) ./customize_zip.sh $(ZIP_DIR)
