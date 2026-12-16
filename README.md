# pinebook-pine64

Build pipeline for the **Pine64 PineBook (Allwinner A64, 2017)**.

This repository contains a Jenkins pipeline that produces a bootable microSD card
image for the PineBook A64:

1. Cross-compiles an **arm64** Linux kernel with the PineBook Device Tree
   (`sun50i-a64-pinebook.dtb`), Realtek RTL8723CS Wi-Fi drivers, and the
   eDP/panel (sun4i-drm / ANX6345) drivers.
2. Builds a **Debian Trixie arm64** rootfs with `mmdebstrap` (including
   `firmware-realtek` from `non-free-firmware` so the Wi-Fi firmware is present
   from the first boot).
3. Assembles a bootable `.img` (U-Boot/SPL at sector 8 KiB, ext4 rootfs,
   `extlinux.conf` via `u-boot-menu`, `fstab` by UUID) and compresses it with
   `xz`.

## Files

* `Jenkinsfile` — declarative Jenkins pipeline (agent label `debian-builder`).
* `scripts/pinebook-wifi-fix.sh` — helper to reload the `rtw8723cs` module and
  regenerate the initramfs after installing `firmware-realtek` (see below).

## Jenkinsfile parameters

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `KERNEL_REPO` | `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git` | Kernel Git repository |
| `KERNEL_REF` | `v7.3` | Kernel tag / branch / commit to build |
| `UBOOT_SPL_BIN` | _(empty)_ | Optional path to `u-boot-sunxi-with-spl.bin` on the agent (flashed at sector 8 KiB) |
| `IMG_SIZE_GB` | `4` | Size of the output `.img` in GB (set to 4 to fit on a 4 GB SD card) |
| `INCLUDE_MATE` | `true` | Install minimal MATE desktop + LightDM in the rootfs (set to `false` for a smaller image) |

> **Tip:** If the image still doesn't fit on a 4 GB card, set `INCLUDE_MATE` to
> `false` to drop the MATE desktop + LightDM packages, which significantly
> reduces the rootfs size.

The output image uses **CalVer** naming (`YY.MM.DD`, no `v` prefix, no SemVer), e.g.
`pinebook-trixie-arm64-26.12.12.img.xz`.

## Required tools on the Jenkins agent

The agent (label `debian-builder`) needs root or passwordless `sudo` for
`losetup`, `mount`, `chroot` and `u-boot-update`:

```
apt-get update && apt-get install -y \
  git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd \
  device-tree-compiler mmdebstrap mkfs.ext4 parted u-boot-tools \
  gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static binfmt-support
```

## Artifacts

After a successful build, the following are archived in `output/`:

* `Image` / `System.map-<kver>` / `config-<kver>` — compiled kernel image
* `sun50i-a64-pinebook.dtb` — PineBook Device Tree binary
* `pinebook-trixie-arm64-YY.MM.DD.img.xz` — compressed bootable SD image (CalVer) — created directly on the Jenkins agent (`scripts/create-sd-image.sh` run with `sudo`) and archived as a Jenkins artifact, ready to flash with Balena Etcher or `dd`.

## Flashing the image

```bash
xz -d pinebook-trixie-arm64-26.12.12.img.xz
sudo dd if=pinebook-trixie-arm64-26.12.12.img of=/dev/<sdX> bs=4M status=progress conv=fsync
```

The PineBook A64 boots microSD before the internal eMMC, so you can test the
new image without touching the existing installation.

## Wi-Fi firmware fix (Realtek RTL8723CS)

A recurring issue on the PineBook is that `rtw8723cs` probes before
`/lib/firmware` is available and fails with:

```
Direct firmware load for rtw88/rtw8703b_fw.bin failed with error -2
probe with driver rtw8723cs failed with error -22
```

Once `firmware-realtek` is installed, reload the module and regenerate the
initramfs so the firmware is available from the next boot:

```bash
./scripts/pinebook-wifi-fix.sh
```

Then verify:

```bash
ip link show            # wlan0 / wlx... should appear
dmesg -T | grep -iE 'rtw|8723|wlan'
nmcli device wifi list --rescan yes
```

## Kernel configuration highlights

Enabled/built as modules for the PineBook A64:

* `CONFIG_ARCH_SUNXI`, `CONFIG_REGULATOR_AXP20X` — Allwinner SoC + PMIC
* `CONFIG_DRM_SUN4I`, `CONFIG_DRM_ANALOGIX_ANX6345`, `CONFIG_DRM_PANEL_SIMPLE`,
  `CONFIG_PWM_SUN4I`, `CONFIG_BACKLIGHT_PWM` — eDP panel / backlight
* `CONFIG_RTW88`, `CONFIG_RTW88_CORE`, `CONFIG_RTW88_SDIO`,
  `CONFIG_RTW88_8723CS`, `CONFIG_RTW88_8703B` — Realtek RTL8723CS Wi-Fi
* Device Tree: `arch/arm64/boot/dts/allwinner/sun50i-a64-pinebook.dtb`

## Boot

U-Boot (or Tow-Boot) loads the kernel + initramfs + DTB via `extlinux.conf`
(managed by `u-boot-menu`). Kernel command line includes
`console=ttyS0,115200 console=tty0 rootwait rw` so output appears both on the
serial console and the internal panel.
