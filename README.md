# pinebook-pine64

Build pipeline for the **Pine64 PineBook (Allwinner A64, 2017)**.

This repository contains a Jenkins pipeline that:

1. Cross-compiles **Linux kernel 7.3** for arm64 with all Pinebook Pine64-specific
   drivers (Allwinner A64 SoC, eDP panel/backlight, AXP20X PMIC, Realtek RTL8723CS
   Wi-Fi via RTW88, USB Ethernet, etc.) and the `sun50i-a64-pinebook.dtb` Device Tree.
2. Builds a **Debian Trixie arm64** rootfs with `mmdebstrap` (including
   `firmware-realtek` from `non-free-firmware`).
3. Produces **TWO** bootable SD card images (`.img.xz`), both with the custom kernel 7.3:

   * `pinebook-debian-installer-arm64-YY.MM.DD.img.xz` — Official Debian Installer ARM64
     SD card image with the custom kernel injected. Boots into the Debian text-based
     installer. MATE desktop is pre-selected via preseed.
   * `pinebook-trixie-arm64-YY.MM.DD.img.xz` — Pre-built Debian Trixie ARM64 system
     with the custom kernel installed. Ready to boot. MATE desktop optional.

The PineBook only boots via SD card. Flash either image to an SD card, boot the
PineBook from it, and proceed.

Reference: https://wiki.debian.org/InstallingDebianOn/PINE64/Pinebook?pow_referer=https%3A%2F%2Fwww.google.com%2F

Hardware: https://pine64.org/devices/pinebook/

## Files

* `Jenkinsfile` — declarative Jenkins pipeline (agent label `debian-builder`).
* `preseed/pinebook-preseed.cfg` — preseed configuration for the Debian Installer
  image (pre-selects MATE desktop, sets locale/keyboard/user, enables non-free-firmware).
* `scripts/create-sd-image.sh` — helper used by the Trixie image stage to assemble
  the bootable SD card from the rootfs + custom kernel.

## Jenkinsfile parameters

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `KERNEL_REF` | `v7.3` | Linux kernel tag, branch or commit to cross-compile |
| `IMG_SIZE_GB` | `4` | Size hint for the pre-built Trixie `.img` in GB (must be below 15 for 16 GB SD cards) |
| `INCLUDE_MATE` | `true` | Include MATE desktop + LightDM in the pre-built Trixie image |

The output images use **CalVer** naming (`YY.MM.DD`, no `v` prefix, no SemVer), e.g.
`pinebook-debian-installer-arm64-26.12.17.img.xz` and
`pinebook-trixie-arm64-26.12.16.img.xz`.

## Required tools on the Jenkins agent

The agent (label `debian-builder`) needs root or passwordless `sudo` for
`losetup`, `mount`, `chroot`:

```
apt-get update && apt-get install -y \
  git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd \
  device-tree-compiler mmdebstrap mkfs.ext4 parted u-boot-tools \
  gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static binfmt-support \
  curl xz-utils util-linux mount
```

## Artifacts

After a successful build, the following are archived in `output/`:

* `pinebook-debian-installer-arm64-YY.MM.DD.img.xz` — compressed bootable
  Debian Installer SD card image with custom kernel 7.3
* `pinebook-trixie-arm64-YY.MM.DD.img.xz` — compressed pre-built Debian Trixie
  SD card image with custom kernel 7.3
* `sun50i-a64-pinebook.dtb` — PineBook Device Tree binary
* `Image` / `System.map-<kver>` / `config-<kver>` — compiled kernel image

## Flashing the image

```bash
xz -d pinebook-debian-installer-arm64-26.12.17.img.xz
sudo dd if=pinebook-debian-installer-arm64-26.12.17.img of=/dev/<sdX> bs=4M status=progress conv=fsync
```

Replace `<sdX>` with your SD card device (e.g. `mmcblk0`, `sdb`). **Double-check
the device before running `dd` — it will erase everything on the target.**

## Using the Debian Installer image

1. Flash the installer `.img` to an SD card (16 GB or larger recommended).
2. Insert the SD card into the PineBook Pine64.
3. Power on — the PineBook boots from SD card before internal eMMC.
4. The Debian text-based installer starts automatically with the custom kernel 7.3.
5. Follow the installation steps:
   - Select language, keyboard, network, etc.
   - When prompted for disk partitioning, choose the target disk
     (internal eMMC `/dev/mmcblk2` or another SD card).
   - At the **tasksel** step, **MATE desktop** is pre-selected.
   - Complete the installation and reboot.
6. The PineBook will boot into the newly installed Debian system with MATE.

## Using the pre-built Trixie image

1. Flash the `.img.xz` to an SD card.
2. Insert the SD card into the PineBook Pine64.
3. Power on — the PineBook boots directly into Debian Trixie with the custom kernel 7.3.
4. Log in with the user created during image build (default: `pinebook` / `password`).

## Kernel configuration highlights (custom kernel 7.3)

Enabled/built as modules for the PineBook A64:

* `CONFIG_ARCH_SUNXI`, `CONFIG_REGULATOR_AXP20X` — Allwinner SoC + PMIC
* `CONFIG_DRM_SUN4I`, `CONFIG_DRM_ANALOGIX_ANX6345`, `CONFIG_DRM_PANEL_SIMPLE`,
  `CONFIG_PWM_SUN4I`, `CONFIG_BACKLIGHT_PWM` — eDP panel / backlight
* `CONFIG_RTW88`, `CONFIG_RTW88_CORE`, `CONFIG_RTW88_SDIO`,
  `CONFIG_RTW88_8723CS`, `CONFIG_RTW88_8703B` — Realtek RTL8723CS Wi-Fi
* `CONFIG_R8169`, `CONFIG_REALTEK_PHY` — Realtek Ethernet
* `CONFIG_USB_NET_DRIVERS`, `CONFIG_USB_USBNET`, `CONFIG_USB_NET_AX8817X`,
  `CONFIG_USB_NET_AX88179_178A`, `CONFIG_USB_NET_RTL8152` — USB Ethernet
* Device Tree: `arch/arm64/boot/dts/allwinner/sun50i-a64-pinebook.dtb`

## Wi-Fi firmware packages (Debian Trixie)

The following firmware packages are installed in the rootfs:

* `firmware-realtek` — Realtek Wi-Fi/Bluetooth firmware (includes `rtw88/rtw8723cs_fw.bin`)
* `firmware-realtek-rtl8723cs-bt` — Realtek RTL8723CS Bluetooth firmware

The kernel 7.3 build also embeds the firmware directly via `CONFIG_EXTRA_FIRMWARE`
(`rtw88/rtw8703b_fw.bin` and `rtw88/rtw8723cs_fw.bin`), so the driver loads the
firmware from the kernel image itself without needing a separate `/lib/firmware`
lookup at boot time.

RTW88_8723CS support follows the Debian kernel team commits:
* https://salsa.debian.org/kernel-team/linux/-/commit/4fa83252675fa7a7be2ea9e3658f5bc5653bb039 (6.12.21-1)
* https://salsa.debian.org/kernel-team/linux/-/commit/4acf7a7bb31b3bde01eb98bc02e6790bc46ee1d1 (6.13.9-1~exp1)

## Debian Installer firmware

The `pinebook-debian-installer-arm64-*.img.xz` image includes the RTL8723CS
firmware directly in the installer's `initrd.img`. This means the Debian
text-based installer can load the Wi-Fi firmware during hardware detection,
before the root filesystem is mounted. You will not see the "missing firmware"
error for `rtw88/rtw8703b_fw.bin` or `rtw88/rtw8723cs_fw.bin` during installation.

## Boot

U-Boot loads the kernel + initramfs + DTB via `extlinux.conf`. Kernel command line
includes `console=ttyS0,115200 console=tty0 rootwait rw` so output appears both on
the serial console and the internal panel.
