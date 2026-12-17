# pinebook-pine64

Build pipeline for the **Pine64 PineBook (Allwinner A64, 2017)**.

This repository contains a Jenkins pipeline that produces a **bootable Debian
Installer ARM64 SD card image** for the PineBook A64, using the official
Debian Installer SD-card images from `deb.debian.org`:

1. Downloads the official Debian Installer ARM64 SD-card images for Pinebook
   (`firmware.pinebook.img.gz` + `partition.img.gz`).
2. Concatenates them into a single bootable SD card image.
3. Optionally injects a preseed file that pre-selects the MATE desktop
   during the text-based installation.
4. Compresses the image with `xz` and archives it as a Jenkins artifact.

The PineBook only boots via SD card. Flash this image to an SD card, boot the
PineBook from it, and run the Debian text-based installation. MATE will be
available for selection (pre-selected when `INCLUDE_MATE=true`).

Reference: https://wiki.debian.org/InstallingDebianOn/PINE64/Pinebook

## Files

* `Jenkinsfile` — declarative Jenkins pipeline (agent label `debian-builder`).
* `preseed/pinebook-preseed.cfg` — preseed configuration that pre-selects
  MATE desktop and sets up basic system configuration.
* `scripts/create-sd-image.sh` — legacy script (kept for reference; no longer
  used by the pipeline).

## Jenkinsfile parameters

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `DEBIAN_VERSION` | `trixie` | Debian release for the installer (trixie, bookworm, etc.) |
| `IMG_SIZE_GB` | `4` | Size hint for the output `.img` in GB (must be below 15 for 16 GB SD cards) |
| `INCLUDE_MATE` | `true` | Pre-select MATE desktop in the installer preseed |

The output image uses **CalVer** naming (`YY.MM.DD`, no `v` prefix, no SemVer), e.g.
`pinebook-debian-installer-arm64-26.12.17.img.xz`.

## Required tools on the Jenkins agent

The agent (label `debian-builder`) needs root or passwordless `sudo` for
`losetup` and `mount`:

```
apt-get update && apt-get install -y \
  curl xz-utils parted util-linux mount
```

## Artifacts

After a successful build, the following is archived in `output/`:

* `pinebook-debian-installer-arm64-YY.MM.DD.img.xz` — compressed bootable
  Debian Installer SD card image (CalVer) — created directly on the Jenkins
  agent and archived as a Jenkins artifact, ready to flash with Balena Etcher
  or `dd`.

## Flashing the image

```bash
xz -d pinebook-debian-installer-arm64-26.12.17.img.xz
sudo dd if=pinebook-debian-installer-arm64-26.12.17.img of=/dev/<sdX> bs=4M status=progress conv=fsync
```

Replace `<sdX>` with your SD card device (e.g. `mmcblk0`, `sdb`). **Double-check
the device before running `dd` — it will erase everything on the target.**

## Using the installer

1. Flash the `.img` to an SD card (16 GB or larger recommended).
2. Insert the SD card into the PineBook Pine64.
3. Power on — the PineBook boots from SD card before internal eMMC.
4. The Debian text-based installer starts automatically.
5. Follow the installation steps:
   - Select language, keyboard, network, etc.
   - When prompted for disk partitioning, choose the target disk
     (internal eMMC `/dev/mmcblk2` or another SD card).
   - At the **tasksel** step, **MATE desktop** is pre-selected (when
     `INCLUDE_MATE=true`). You can adjust as needed.
   - Complete the installation and reboot.
6. The PineBook will boot into the newly installed Debian system with MATE.

## Wi-Fi on PineBook (Realtek RTL8723CS)

The PineBook uses the Realtek RTL8723CS Wi-Fi chip. The Debian installer
loads firmware automatically when `non-free-firmware` is enabled (which it is
by default in the preseed). After installation, if Wi-Fi does not work:

```bash
sudo apt-get install firmware-realtek
sudo modprobe -r rtw8723cs
sudo modprobe rtw8723cs
```

## Boot

U-Boot loads the Debian installer kernel + initramfs + DTB. The installer uses
the serial console (`/dev/ttyS0,115200`) by default. Connect a USB-to-serial
adapter to the PineBook's debug header if you need to see boot messages
before the display is initialized.
