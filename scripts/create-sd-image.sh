#!/usr/bin/env bash
#
# create-sd-image.sh
#
# Creates a bootable microSD card image for the PineBook A64.
# Must be run on a Linux machine with root/sudo access (for losetup, mount, chroot).
#
# Usage: create-sd-image.sh <work_dir> <output_dir> <img_name> <img_size_gb> [uboot_spl_bin]
#
# Expects the following files/dirs inside <work_dir>:
#   rootfs/             - Debian Trixie arm64 rootfs (from mmdebstrap)
#   kernel-version      - file containing KERNEL_VERSION
#   kernel-install/     - modules_install output (lib/modules/<kver>)
#   Image               - kernel image
#   System.map-<kver>   - kernel system map
#   config-<kver>       - kernel config
#   sun50i-a64-pinebook.dtb - device tree binary
#
# Output: <output_dir>/<img_name>.xz
#
set -euo pipefail

WORK_DIR="$1"
OUTPUT_DIR="$2"
IMG_NAME="$3"
IMG_SIZE_GB="$4"
UBOOT_SPL_BIN="${5:-}"

ROOTFS_DIR="${WORK_DIR}/rootfs"
MNT_DIR="${WORK_DIR}/mnt-root"
IMG_PATH="${OUTPUT_DIR}/${IMG_NAME}"

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"

# Read kernel version
. "${WORK_DIR}/kernel-version"
export KERNEL_VERSION

mkdir -p "${MNT_DIR}"
rm -f "${IMG_PATH}"

# Create sparse image file
truncate -s "${IMG_SIZE_GB}G" "${IMG_PATH}"

# msdos partition table, first 16 MiB left free for U-Boot/SPL
parted -s "${IMG_PATH}" mklabel msdos
parted -s "${IMG_PATH}" mkpart primary ext4 16MiB 100%

# Set up loop device
LOOP_DEV="$(sudo losetup --find --show --partscan "${IMG_PATH}")"

cleanup() {
    set +e
    mountpoint -q "${MNT_DIR}/dev/pts" && sudo umount -lf "${MNT_DIR}/dev/pts"
    mountpoint -q "${MNT_DIR}/dev" && sudo umount -lf "${MNT_DIR}/dev"
    mountpoint -q "${MNT_DIR}/proc" && sudo umount -lf "${MNT_DIR}/proc"
    mountpoint -q "${MNT_DIR}/sys" && sudo umount -lf "${MNT_DIR}/sys"
    mountpoint -q "${MNT_DIR}" && sudo umount -lf "${MNT_DIR}"
    [ -n "${LOOP_DEV:-}" ] && sudo losetup -d "${LOOP_DEV}" 2>/dev/null || true
}
trap cleanup EXIT

PART_DEV="${LOOP_DEV}p1"
for _ in $(seq 1 20); do
    [ -b "${PART_DEV}" ] && break
    sleep 0.25
done

if [ ! -b "${PART_DEV}" ]; then
    echo "ERROR: Partition device ${PART_DEV} not available" >&2
    exit 1
fi

mkfs.ext4 -F -L "debian-root" "${PART_DEV}"
mount "${PART_DEV}" "${MNT_DIR}"

# Copy rootfs into the image
sudo cp -a "${ROOTFS_DIR}/." "${MNT_DIR}/"

# Install the compiled kernel directly into the image
mkdir -p "${MNT_DIR}/boot/dtbs/${KERNEL_VERSION}/allwinner"
mkdir -p "${MNT_DIR}/lib/modules/${KERNEL_VERSION}"
sudo cp "${WORK_DIR}/Image" "${MNT_DIR}/boot/vmlinuz-${KERNEL_VERSION}"
sudo cp "${WORK_DIR}/System.map-${KERNEL_VERSION}" "${MNT_DIR}/boot/System.map-${KERNEL_VERSION}"
sudo cp "${WORK_DIR}/config-${KERNEL_VERSION}" "${MNT_DIR}/boot/config-${KERNEL_VERSION}"
sudo cp -a "${WORK_DIR}/kernel-install/lib/modules/${KERNEL_VERSION}/." "${MNT_DIR}/lib/modules/${KERNEL_VERSION}/"
sudo cp "${WORK_DIR}/sun50i-a64-pinebook.dtb" "${MNT_DIR}/boot/dtbs/${KERNEL_VERSION}/allwinner/sun50i-a64-pinebook.dtb"

# Bind mounts for chroot
sudo mount --bind /dev "${MNT_DIR}/dev"
sudo mount --bind /dev/pts "${MNT_DIR}/dev/pts"
sudo mount -t proc proc "${MNT_DIR}/proc"
sudo mount -t sysfs sys "${MNT_DIR}/sys"

# chroot into the image to finalize the system
sudo chroot "${MNT_DIR}" /bin/bash -euo pipefail -c "
    depmod -a '${KERNEL_VERSION}'
    update-initramfs -c -k '${KERNEL_VERSION}'
    systemctl enable NetworkManager
    if [ -e /lib/systemd/system/lightdm.service ]; then
        systemctl enable lightdm
        systemctl set-default graphical.target
    fi
"

# Generate fstab by UUID
ROOT_UUID="$(sudo blkid -s UUID -o value "${PART_DEV}")"
cat <<EOF | sudo tee "${MNT_DIR}/etc/fstab" > /dev/null
UUID=${ROOT_UUID}  /  ext4  errors=remount-ro,noatime  0  1
EOF

# Generate extlinux.conf manually (u-boot-update is not available as a Debian package)
sudo mkdir -p "${MNT_DIR}/boot/extlinux"
cat > "${MNT_DIR}/boot/extlinux/extlinux.conf" <<EXLINUX_EOF
DEFAULT linux
LABEL linux
    MENU LABEL Debian Trixie (Pinebook A64) ${KERNEL_VERSION}
    KERNEL /boot/vmlinuz-${KERNEL_VERSION}
    INITRD /boot/initrd.img-${KERNEL_VERSION}
    FDT /boot/dtbs/${KERNEL_VERSION}/allwinner/sun50i-a64-pinebook.dtb
    APPEND console=ttyS0,115200 console=tty0 rootwait rw
EXLINUX_EOF
sudo cp "${MNT_DIR}/boot/extlinux/extlinux.conf" "${MNT_DIR}/boot/extlinux/extlinux.conf" 2>/dev/null || true

# Flash U-Boot + SPL at sector 8 KiB when a binary is provided
if [ -n "${UBOOT_SPL_BIN}" ] && [ -f "${UBOOT_SPL_BIN}" ]; then
    sudo dd if="${UBOOT_SPL_BIN}" of="${LOOP_DEV}" bs=1024 seek=8 conv=notrunc status=none
fi

sync
cleanup
trap - EXIT

# Compress the image
xz -T0 -k -f "${IMG_PATH}"

echo "Image created: ${IMG_PATH}.xz"
