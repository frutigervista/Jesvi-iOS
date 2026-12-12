# Galaxy S20 FE (r8s)

Status: **unmaintained** — no r8s build (UEFI/kernel) has booted on this phone yet, so the
installer profile stays unfilled. Identity, partitions and chip IDs are now measured on this
SM-G780F (G780FXXSOFYJ1) in TWRP (2026-12-12), and the Mu-Silicium `r8sPkg` UEFI now
compiles in CI (2026-12-12, not booted). Maintainer: wanted.

This is the **Exynos 990** S20 FE (SM-G780F / SM-G780G, `r8s`). It is **not** the Snapdragon
SM-G781 (`r8q`): that is a different SoC and cannot use the Exynos 990 base.

Start with [docs/porting/new-device.md](../../../docs/porting/new-device.md).

## What is already mapped

`target.conf` inherits `x1slte` for the shared Exynos 990 kernel/platform and overrides the
parts where the S20 FE is a different phone. `common/devices/r8s.conf` holds the loader map.

| Area | r8s hardware | Differs from S20 (`x1slte`) |
|---|---|---|
| Display | EA8079, 1080x2400 @ 60/120 Hz, command mode + DSC | S20 uses `s6e3hab` 1440x3200 |
| Touch | Zinitix ZT7650 @0x20 on i2c-5 (hsi2c 108d0000 / hsi2c15); this unit's STM FTS @0x49 probe fails | S20 uses `sec_ts` y79a |
| Wi-Fi | Qualcomm QCA6390 on PCIe → `ath11k` | S20 uses Broadcom BCM4375 → `WIFI_ATH11K=1` |
| Bluetooth | QCA6390 (`qcom_qca`, Rome-class fw) | not Broadcom |
| Flash/torch | Richtek RT8547 | S20 uses `s2mpb02` |
| Vibrator | MAX77705 integrated haptic (linear, PWM/128) | S20 uses `cs40l25` |
| Sensor hub + GNSS | Broadcom BCM4775 B1 (stock `ssp,BCM4773`) | S20 uses `bcm_sensorhub_a1` |
| Charger / gauge | Maxim MAX77705 + S2MPS19 PMIC | shared with S20 |
| Audio amps | 2x Cirrus CS35L40 | board routing differs |
| Modem | Samsung S5123 CP, LTE only | S20 has BCM + 5G sibling |
| Cameras | 12 MP main + 8 MP 3x tele + 12 MP ultrawide + 32 MP front | no XNU camera profile yet |
| Fingerprint | Goodix GW9558 optical in-display | S20 is ultrasonic |

Sources: mainline `exynos990-r8s.dts` ([pulpoff/linux-r8s](https://github.com/pulpoff/linux-r8s)),
[LineageOS android_device_samsung_r8s](https://github.com/LineageOS/android_device_samsung_r8s),
and [bshbsh404/galaxy-s20fe-mainline-linux](https://github.com/bshbsh404/galaxy-s20fe-mainline-linux).
These are Linux/Android facts; they are not yet proof for the XNU drivers in this tree.

The board drivers for ZT7650, QCA6390/ath11k, MAX77705 haptic, RT8547 and BCM4775 are **not
ported to XNU here**, so `TARGET_BOOTARGS` keeps them off. The shared Exynos 990 pieces
(CPU/DVFS, GPU/Mali, display engine, UFS, USB, MAX77705 charger) come from the platform.

## Stock firmware facts (G780FXXSOFYJ1, EVR, Android 13)

Unpacked offline from the stock `…G780FXXSOFYJ1…EVR.zip` and **confirmed on the phone in
TWRP (2026-12-12)** with `getprop`, `/proc/partitions`, `/dev/block/mapper` and a direct
read of the `super` LP head (`lpdump` hangs on this TWRP, so the metadata was read with a
read-only `dd` and its geometry/checksums verified on the host).

- Samsung PIT↔by-name remap (same as S20): live `super` = PIT `METADATA` (`0x232800000`,
  9,437,184,000 B), `boot` = PIT `BLCMD` (61,865,984 B), `recovery` = PIT `BOOT`
  (69,009,408 B). The small 1,000 MiB PIT `SUPER` and PIT `RECOVERY` slots are **not** the
  live partitions.
- super LP geometry (both slots): `metadata_max_size` 65536, 2 slots, `logical_block_size`
  4096, first logical sector 2048, `group_basic` max 9,432,989,696. Stash = super − 2 MiB.
  - **Active slot 0** (what the phone boots; live `/dev/block/mapper` sizes match): `system`
    4,913,467,392 / `vendor` 1,235,472,384 / `product` 753,115,136 / `odm` 540,672, last
    logical end `0x19b7d4000`, **block-device alignment 4096**.
  - **Slot 1 is stale and larger**: `system` ends `0x17116a000`, `odm` ends `0x214a26000`,
    alignment 1 MiB. The iOS headroom constants (`SUPER_TAIL_START` `0x214b00000`,
    `system_max_bytes` `0x171200000`) come from this stale map; they are safe headroom but
    do not describe the live stock map. `android.json` records slot 0.
- `userdata` is not fixed by the PIT (`SPU` size is 0): measured on this unit as
  116,259,794,944 B (`/dev/block/sda32`, a 128 GB phone).
- RAM measured as 6 GB (`ro.boot.ddr_size=6`, MemTotal 5,593,832 kB; `draminfo …6G`), so
  `EL2_EARLYMEM` `0x97EE00000` applies; an 8 GB unit would need its own top.
- Boot DTB: the firmware AP's tree differs from the pinned generic Exynos 990 DTB only in the
  order of `dp_default`/`camera_default` in the `exynos-bts` `list-scen` property (all 1915
  nodes equal), so the pinned DTB stays valid (stock hashes: DTB `f0a7cd61…`, DTBH
  `30c57690…`). The table in this unit's live by-name `boot` (read 2026-12-12, 340,940 B) is
  the pinned one — inner DTB `ffcad4d6…e22b`, DTBH `959687…c51b276` — so `r8s.conf` uses the
  shared `inputs/r8s/stock-boot-dtbh.img`, which `tools/devices/fetch-boot-dtb.sh inputs/r8s`
  reproduces byte-for-byte with no phone.

## What is still missing (why status stays unmaintained)

Storage, bootloader and RAM are now measured on this phone. What still blocks support:

- A **booted** Mu-Silicium **r8sPkg** UEFI. The package in
  `devices/exynos990/y2s/legacy/uefi-y2s/Platforms/Samsung/r8sPkg` (1080x2400, 6 GB
  MemoryMapLib, `Resources/Configs/r8s.toml`) now compiles in CI (2026-12-12, see below);
  it has not booted, and its real FD base / s-boot EL2 code slots still need a serial-log
  check. The built `Mu-r8s.img` is provisioned locally at `inputs/r8s/Mu-r8s.img`.
- An iOS image layout (draft in `device.json`/`ROOT_SUPER_LEN`: system window `0x171200000`,
  loader log at `SUPER_TAIL_START` `0x214b00000`) to confirm once a kernel/system.apfs exists.
- Per-driver bring-up evidence (serial log with `EXIT=0`) before any status change.
- XNU drivers for the r8s-specific chips above (ZT7650 touch, QCA6390 Wi-Fi/BT, RT8547 flash,
  BCM4775 hub, MAX77705 haptic, CS35L40 amps) and the Goodix GW9558 optical fingerprint.
- Note: this unit reports `ro.boot.verifiedbootstate=orange` and `warranty_bit=1` (Knox
  already tripped by the earlier Linux port), so the restore/OTA path is non-stock.

## UEFI scaffold (r8sPkg)

`r8sPkg` is derived from `x1sltePkg` with the r8s 6 GB memory map (see
`Platforms/Samsung/r8sPkg/Library/MemoryMapLib/MemoryMapLib.c`) and a 1080x2400
framebuffer. Build it from upstream Mu-Silicium the same way as `y2s` (Linux arm64 is
required; the EDK2/NuGet toolchain does not run on Fedora):

```sh
git clone https://github.com/Project-Silicium/Mu-Silicium.git <work>/Mu-Silicium
cd <work>/Mu-Silicium
git submodule update --init --depth 1
overlay=<checkout>/devices/exynos990/y2s/legacy/uefi-y2s
cp -R "$overlay/Platforms/Samsung/r8sPkg" Platforms/Samsung/
cp "$overlay/Resources/Configs/r8s.toml" Resources/Configs/
cp <checkout>/inputs/r8s/stock-boot-dtb.img Resources/DTBs/r8s.dtb
cp "$overlay/BootManagerLib/XnuLoader."{c,h} Silicon/Silicium/SiliciumPkg/Library/BootManagerLib/
git apply "$overlay/r8s.patch"
python3 build_uefi.py -d r8s -r RELEASE
```

This produces `Build/r8sPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd` and `Mu-r8s.img`, which
`xnu/mkxnuimg.py` finds through `UEFI_TARGET=r8s`. `r8s.patch` is the generic XNU-loader
hook (identical to `y2s.patch`).

The same recipe runs in CI (`.github/workflows/r8s-firmware.yml`, `ubuntu-24.04-arm`); run
`48973090617` (2026-12-12) succeeded and produced a 2,445,312-byte `Mu-r8s.img`
(`sha256 aca52b0c56647952c244571ce19c0731fe468c518d9ff58ba747d157bd018857`) with an empty
0x80000 XNUP payload slot, provisioned locally as `inputs/r8s/Mu-r8s.img` (not committed;
`inputs/` is private). This is a **build** check only: the s-boot EL2 code slots and splash
size are still assumptions, and the image needs a serial log plus display/touch bring-up
before any status change.

## Image build (shared Exynos 990 path)

`r8s` is registered as a build-only target on the `tools/y2s/build-image.sh` path
(`manage.IMAGE_BUILD_TARGETS`; not in `IMAGE_TARGETS`, so it is not packageable/flashable
while unmaintained). It reuses the shared Exynos 990 kernel and userland, its own
`inputs/r8s/Mu-r8s.img` and stock DTBH, and the first-boot line in
`devices/exynos990/r8s/r8s.cmdline` (platform drivers only; the r8s-only chips are off).

```sh
bash ci/build-kernel.sh 4 r8s        # macOS; shared Exynos 990 build -> out/experimental/r8s/mach.r8s
BOARD=r8s UEFI=inputs/r8s/Mu-r8s.img KERNEL=out/experimental/r8s/mach.r8s \
    ROOT=userland/root.apfs bash tools/y2s/build-image.sh
```

`manage.py images --device r8s --development` runs the full orchestration once the Apple
extraction (`sysimage/*`), `userland/root.apfs` and the local inputs above are present. The
result is an unqualified development candidate: it has not booted, and the loader's FD base,
EL2 code slots and splash size still need a serial-log check.

## Measurement checklist

With the phone on stock Android, a full TWRP backup, and macOS:

1. **Identity** (Android/TWRP shell):
   ```sh
   getprop ro.product.model          # SM-G780F / SM-G780G
   getprop ro.boot.bootloader        # fill TARGET_ASSERT_BOOTLOADER
   getprop ro.boot.hardware          # exynos990
   ```
2. **Backup first.** Confirm you can restore before writing anything.
3. **Partitions** (TWRP shell, no writes) — **done 2026-12-12**:
   ```sh
   ls -l /dev/block/by-name | sed -n '1,80p'
   cat /proc/partitions
   blockdev --getsize64 /dev/block/by-name/super
   # lpdump hangs on this TWRP; read the LP head instead and parse it on the host:
   dd if=/dev/block/by-name/super bs=4096 count=64 2>/dev/null > super_head.bin
   ```
   Recorded `boot`, `recovery`, `super`, `userdata`; active slot 0 and stale slot 1 LP differ
   (see above). Sanitize serials.
4. **RAM**: `cat /proc/meminfo | head`; cross-check the DT reserved-memory top. If 6 GB, the
   mainline map in `common/devices/r8s.conf` applies; if 8 GB, re-derive `EL2_EARLYMEM`.
5. **Stock boot DTB** — **done 2026-12-12**: the firmware `AP_*.tar.md5` tree differs from the
   pinned one only in a benign `exynos-bts` `list-scen` order, and the live by-name `boot`
   table is byte-identical to the pin (`ffca…`/`959687…`), so no re-pin is needed. Provision
   it with `tools/devices/fetch-boot-dtb.sh inputs/r8s`.
6. **Hardware IDs** — **confirmed in TWRP dmesg 2026-12-12**: `ea8079_r8s` panel,
   `zt_ts_device 5-0020` ZT7650 (i2c-5; FTS `5-0049` probe fails), `cnss-qca6390` Wi-Fi,
   `leds-rt8547` flash, SSP `ssp,BCM4773` hub, `max77705` + `s2mps19` PMIC/charger/haptic,
   `cs35l40` amps, `s5123` modem, `fps_gw9558` Goodix fingerprint; cameras at i2c-7
   (EEPROMs 0x50/0x54/0x55/0x51).
7. **Fill in the profile:** `target.conf` (bootloader, RAM, confirmed chips) and
   `android.json` (active slot 0) are done; still open are `device.json` `models`/
   `bootloaders`/`evidence`, a re-checked `common/devices/r8s.conf` memory top, and any
   per-unit values (8 GB / 256 GB).
8. **Build the loader/UEFI for r8s first**, bring up serial logging and display/touch, then
   storage. Do not attempt a write-enabled install until a preflight ZIP is proven.

Never touch EFS, modem, bootloader or param partitions (`PLATFORM_PROTECTED_PARTITIONS`).
