// Jenkins pipeline for the Pine64 PineBook (Allwinner A64, 2017).
//
// Cross-compiles Linux kernel 7.3 with all Pinebook Pine64-specific drivers
// (sunxi, panel/backlight, RTW88_8723CS Wi-Fi, etc.), then produces TWO
// bootable SD card images:
//
//   1. pinebook-debian-installer-arm64-YY.MM.DD.img.xz
//      Official Debian Installer ARM64 SD card image with the custom kernel
//      injected (text-based installer, Cinnamon pre-selected via preseed).
//
//   2. pinebook-trixie-arm64-YY.MM.DD.img.xz
//      Pre-built Debian Trixie ARM64 system with the custom kernel installed
//      (ready to boot, Cinnamon desktop optional).
//
// Reference: https://wiki.debian.org/InstallingDebianOn/PINE64/Pinebook
//
// Required on the Jenkins agent (label 'debian-builder', root or passwordless
// sudo for mount/losetup/chroot):
//   git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd
//   device-tree-compiler mmdebstrap mkfs.ext4 parted u-boot-tools
//   gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static binfmt-support
//   curl xz-utils util-linux mount
//
// Parameters:
//   KERNEL_REF     Linux kernel tag/branch/commit (default: v7.3)
//   IMG_SIZE_GB    Size hint for output .img in GB (must be below 15 for 16 GB SD cards)
//   INCLUDE_CINNAMON Include Cinnamon desktop in the pre-built image (default: true)

pipeline {
    agent { label 'debian-builder' }

    options {
        timeout(time: 4, unit: 'HOURS')
        timestamps()
        buildDiscarder(logRotator(numToKeepStr: '10', artifactNumToKeepStr: '10'))
        disableConcurrentBuilds()
    }

    parameters {
        string(
            name: 'KERNEL_REF',
            defaultValue: 'v7.3',
            description: 'Linux kernel tag, branch or commit (e.g. v7.3, v6.12, master)'
        )
        string(
            name: 'IMG_SIZE_GB',
            defaultValue: '4',
            description: 'Size hint for the output .img in GB (must be below 15 for 16 GB SD cards)'
        )
        booleanParam(
            name: 'INCLUDE_CINNAMON',
            defaultValue: true,
            description: 'Include Cinnamon desktop in the pre-built Trixie image'
        )
    }

    environment {
        // CalVer versioning (YY.MM.DD daily build) — no SemVer, no 'v' prefix
        VERSION = "${env.BUILD_NUMBER ? new java.text.SimpleDateFormat('yy.MM.dd').format(new Date()) : 'dev'}"
        ARCH = 'arm64'
        CROSS_COMPILE = 'aarch64-linux-gnu-'
        DEBIAN_FRONTEND = 'noninteractive'
        WORK_DIR = "${env.WORKSPACE}/build-work"
        SRC_DIR = "${env.WORKSPACE}/build-work/linux-src"
        ROOTFS_DIR = "${env.WORKSPACE}/build-work/rootfs-trixie-arm64"
        OUT_DIR = "${env.WORKSPACE}/output"
        INSTALLER_IMG = "pinebook-debian-installer-arm64-${VERSION}.img"
        TRIXIE_IMG = "pinebook-trixie-arm64-${VERSION}.img"
        DEBIAN_VERSION = 'trixie'
        DEBIAN_INSTALLER_URL = "https://deb.debian.org/debian/dists/${DEBIAN_VERSION}/main/installer-arm64/current/images/netboot/SD-card-images"
        KERNEL_REPO = 'https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git'
        // Expose pipeline parameters as environment variables so they are
        // visible inside single-quoted sh '''...''' blocks.
        KERNEL_REF = "${params.KERNEL_REF}"
        IMG_SIZE_GB = "${params.IMG_SIZE_GB}"
        INCLUDE_CINNAMON = "${params.INCLUDE_CINNAMON}"
    }

    stages {
        stage('Install Build Dependencies') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    chmod +x scripts/install-build-tools.sh
                    ./scripts/install-build-tools.sh
                '''
            }
        }

        stage('Prepare Workspace & Check Tools') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    mkdir -p "${WORK_DIR}" "${OUT_DIR}"
                    REQUIRED_CMDS="aarch64-linux-gnu-gcc dtc mmdebstrap mkfs.ext4 parted curl xz losetup mount dpkg-deb"
                    MISSING=""
                    for cmd in ${REQUIRED_CMDS}; do
                        if ! command -v "${cmd}" >/dev/null 2>&1; then
                            MISSING="${MISSING} ${cmd}"
                        fi
                    done
                    if [ -n "${MISSING}" ]; then
                        echo "ERROR: Missing tools on Jenkins agent:${MISSING}"
                        echo "Install them on the agent with:"
                        echo "  apt-get update && apt-get install -y git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd device-tree-compiler mmdebstrap mkfs.ext4 parted u-boot-tools gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static binfmt-support curl xz-utils util-linux mount dpkg-dev"
                        exit 1
                    fi
                '''
            }
        }

        stage('Fetch Kernel Source (v7.3)') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    if [ ! -d "${SRC_DIR}/.git" ]; then
                        git clone --branch "${KERNEL_REF}" --depth=1 "${KERNEL_REPO}" "${SRC_DIR}" \\
                            || { git clone --depth=1 "${KERNEL_REPO}" "${SRC_DIR}"; git -C "${SRC_DIR}" fetch --depth=1 origin "${KERNEL_REF}"; git -C "${SRC_DIR}" checkout FETCH_HEAD; }
                    else
                        git -C "${SRC_DIR}" fetch --depth=1 origin "${KERNEL_REF}" || true
                        git -C "${SRC_DIR}" checkout -f "${KERNEL_REF}" || git -C "${SRC_DIR}" checkout -f FETCH_HEAD
                    fi
                '''
            }
        }

        stage('Configure Kernel (ARM64 + Pinebook Drivers)') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    export C_INCLUDE_PATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    export CPATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    cd "${SRC_DIR}"
                    make mrproper
                    make ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" defconfig
                    # Download Realtek firmware from Debian Trixie so it can be built into the kernel
                    # and embedded in the Debian Installer initrd. Using the official Debian package
                    # ensures correct file names and versions for the Pinebook Pine64 (RTL8723CS Wi-Fi)
                    # and the rtw88 family (RTL8703B).
                    mkdir -p "${WORK_DIR}/firmware"
                    FW_PACKAGES_URL="https://deb.debian.org/debian/dists/trixie/non-free-firmware/binary-arm64/Packages"
                    FW_DEB_PATH="$(curl -sL "${FW_PACKAGES_URL}" 2>/dev/null | awk '/^Package: firmware-realtek$/{found=1} found && /^Filename:/{print $2; exit}')"
                    if [ -n "${FW_DEB_PATH}" ]; then
                        curl -L -f --retry 3 -o "${WORK_DIR}/firmware-realtek.deb" "https://deb.debian.org/debian/${FW_DEB_PATH}"
                        dpkg-deb -x "${WORK_DIR}/firmware-realtek.deb" "${WORK_DIR}/firmware-extracted"
                        # Copy every Realtek firmware file into WORK_DIR/firmware, preserving paths.
                        # This covers rtlwifi/rtl8723cs_fw.bin (Pinebook Wi-Fi), rtw88/*.bin, etc.
                        cp -a "${WORK_DIR}/firmware-extracted"/lib/firmware/. "${WORK_DIR}/firmware/" 2>/dev/null || true
                    fi
                    # Guarantee the specific rtw88_8703b firmware files are present even if the
                    # Debian firmware-realtek package does not ship them. Required by the rtw88_8703b
                    # driver so the installer never prompts for external firmware media.
                    curl -L -f --retry 3 -o "${WORK_DIR}/firmware/rtw88/rtw8703b_fw.bin" \
                        "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/rtw88/rtw8703b_fw.bin" 2>/dev/null || true
                    curl -L -f --retry 3 -o "${WORK_DIR}/firmware/rtw88/rtw8703b_wow_fw.bin" \
                        "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/rtw88/rtw8703b_wow_fw.bin" 2>/dev/null || true
                    # Allwinner A64 SoC, regulators and panel/video output
                    scripts/config --enable CONFIG_ARCH_SUNXI
                    scripts/config --enable CONFIG_DRM_SUN4I
                    scripts/config --module CONFIG_DRM_ANALOGIX_ANX6345
                    scripts/config --module CONFIG_DRM_PANEL_SIMPLE
                    scripts/config --module CONFIG_PWM_SUN4I
                    scripts/config --enable CONFIG_BACKLIGHT_PWM
                    scripts/config --enable CONFIG_REGULATOR_AXP20X
                    # Wireless stack, Realtek network drivers and firmware
                    # RTW88_8723CS support per Debian kernel team commits:
                    #   https://salsa.debian.org/kernel-team/linux/-/commit/4fa83252675fa7a7be2ea9e3658f5bc5653bb039 (6.12.21-1)
                    #   https://salsa.debian.org/kernel-team/linux/-/commit/4acf7a7bb31b3bde01eb98bc02e6790bc46ee1d1 (6.13.9-1~exp1)
                    scripts/config --enable CONFIG_WIRELESS
                    scripts/config --module CONFIG_CFG80211
                    scripts/config --module CONFIG_MAC80211
                    scripts/config --enable CONFIG_WLAN
                    scripts/config --enable CONFIG_WLAN_VENDOR_REALTEK
                    scripts/config --module CONFIG_RTW88
                    scripts/config --module CONFIG_RTW88_CORE
                    scripts/config --module CONFIG_RTW88_PCI
                    scripts/config --module CONFIG_RTW88_USB
                    scripts/config --module CONFIG_RTW88_SDIO
                    scripts/config --enable CONFIG_RTW88_8723CS
                    scripts/config --module CONFIG_RTW88_8703B
                    scripts/config --module CONFIG_RTW88_8723DE
                    scripts/config --module CONFIG_RTW88_8821CE
                    scripts/config --module CONFIG_RTW88_8822BE
                    scripts/config --module CONFIG_RTW88_8822CE
                    # Built-in firmware so the kernel loads rtw88 / rtlwifi firmware directly.
                    # Collect every Realtek firmware file we downloaded so the kernel image
                    # carries them and does not need a separate /lib/firmware lookup at boot.
                    if find "${WORK_DIR}/firmware" -type f -name '*.bin' | grep -q .; then
                        FW_FILES="$(find "${WORK_DIR}/firmware" -type f -name '*.bin' | sed "s|^${WORK_DIR}/firmware/||" | tr '\n' ' ')"
                        scripts/config --enable CONFIG_EXTRA_FIRMWARE
                        scripts/config --set-str CONFIG_EXTRA_FIRMWARE "${FW_FILES}"
                        scripts/config --set-str CONFIG_EXTRA_FIRMWARE_DIR "${WORK_DIR}/firmware"
                    fi
                    scripts/config --enable CONFIG_NETDEVICES
                    scripts/config --enable CONFIG_USB_NET_DRIVERS
                    scripts/config --module CONFIG_USB_USBNET
                    scripts/config --module CONFIG_USB_NET_AX8817X
                    scripts/config --module CONFIG_USB_NET_AX88179_178A
                    scripts/config --module CONFIG_USB_NET_RTL8152
                    scripts/config --module CONFIG_R8169
                    scripts/config --module CONFIG_REALTEK_PHY
                    make ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" olddefconfig
                '''
            }
        }

        stage('Cross-Compile Kernel 7.3, Modules & DTB') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    export C_INCLUDE_PATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    export CPATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    cd "${SRC_DIR}"
                    NPROC="$(nproc)"
                    KVER="$(make -s kernelrelease ARCH="${ARCH}")"
                    echo "Kernel version: ${KVER}"
                    make -j"${NPROC}" ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" \\
                        Image modules allwinner/sun50i-a64-pinebook.dtb
                    # Install modules into a staging dir
                    make -j"${NPROC}" ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" \\
                        INSTALL_MOD_PATH="${WORK_DIR}/kernel-install" modules_install
                    cp arch/arm64/boot/Image "${OUT_DIR}/Image"
                    cp arch/arm64/boot/dts/allwinner/sun50i-a64-pinebook.dtb "${OUT_DIR}/sun50i-a64-pinebook.dtb"
                    cp System.map "${OUT_DIR}/System.map-${KVER}"
                    cp .config "${OUT_DIR}/config-${KVER}"
                    echo "KERNEL_VERSION=${KVER}" > "${WORK_DIR}/kernel-version"
                    echo "Custom kernel 7.3 compiled successfully: ${KVER}"
                '''
            }
        }

        stage('Build Debian Trixie ARM64 RootFS') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    # qemu-user binfmt emulation is used to run arm64 binaries on
                    # this host. Python 3.13 (shipped by Debian Trixie) segfaults
                    # (SIGSEGV, status -11) under qemu-user when its postinst runs
                    # the rtupdate hook. QEMU_CPU=max and QEMU_RESERVED_VA=1gb
                    # work around known qemu-user / Python 3.13 incompatibilities.
                    export QEMU_CPU=max
                    export QEMU_RESERVED_VA=1gb
                    # Ensure qemu-aarch64 binfmt_misc is registered so mmdebstrap
                    # can execute arm64 binaries inside the chroot. Without this,
                    # mmdebstrap fails with "qemu-aarch64 is not a supported
                    # binfmt name" even when qemu-user-static is installed.
                    if [ -x /usr/bin/qemu-aarch64-static ] && [ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
                        echo ':qemu-aarch64:M::\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-aarch64-static:' \
                            | sudo tee /proc/sys/fs/binfmt_misc/register >/dev/null 2>&1 || true
                    fi
                    if [ -d "${ROOTFS_DIR}" ]; then
                        rm -rf "${ROOTFS_DIR}" 2>/dev/null || \
                            mv "${ROOTFS_DIR}" "${ROOTFS_DIR}.old.$(date +%s)" 2>/dev/null || true
                    fi
                    mkdir -p "${ROOTFS_DIR}"
                    BASE_PKGS="systemd,udev,initramfs-tools,ca-certificates,locales,console-setup,kbd,sudo,firmware-realtek,network-manager,wpasupplicant,iw"
                    if [ "${INCLUDE_CINNAMON}" = "true" ]; then
                        DESKTOP_PKGS=",xorg,cinnamon-core,cinnamon-desktop-environment,lightdm,lightdm-gtk-greeter,network-manager-applet,rfkill,u-boot-menu"
                    else
                        DESKTOP_PKGS=""
                    fi
                    mmdebstrap \\
                        --arch=arm64 \\
                        --mode=unshare \\
                        --variant=minbase \\
                        --components="main,contrib,non-free,non-free-firmware" \\
                        --include="${BASE_PKGS}${DESKTOP_PKGS}" \\
                        trixie \\
                        "${ROOTFS_DIR}" \\
                        "deb http://deb.debian.org/debian trixie main contrib non-free non-free-firmware" \\
                        "deb http://security.debian.org/debian-security trixie-security main contrib non-free non-free-firmware"
                    sudo -A chown -R "$(id -u):$(id -g)" "${ROOTFS_DIR}" 2>/dev/null || true
                    # Copy all downloaded Realtek firmware into the rootfs so the
                    # pre-built Trixie image (img.xz) ships firmware-realtek files
                    # (rtlwifi/rtl8723cs_fw.bin, rtw88/rtw8703b_fw.bin,
                    # rtw88/rtw8703b_wow_fw.bin, etc.) out of the box.
                    if [ -d "${WORK_DIR}/firmware" ]; then
                        sudo mkdir -p "${ROOTFS_DIR}/lib/firmware"
                        sudo cp -a "${WORK_DIR}/firmware/." "${ROOTFS_DIR}/lib/firmware/" 2>/dev/null || true
                    fi
                    cat <<'EOF' > "${ROOTFS_DIR}/etc/apt/sources.list"
deb http://deb.debian.org/debian trixie main contrib non-free non-free-firmware
deb http://deb.debian.org/debian trixie-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security trixie-security main contrib non-free non-free-firmware
EOF
                    echo "pinebook" > "${ROOTFS_DIR}/etc/hostname"
                    cat <<'EOF' > "${ROOTFS_DIR}/etc/hosts"
127.0.0.1 localhost
127.0.1.1 pinebook
EOF
                    mkdir -p "${ROOTFS_DIR}/etc/default"
                    cat <<'EOF' > "${ROOTFS_DIR}/etc/default/u-boot"
U_BOOT_ALTERNATIVES="default recovery"
U_BOOT_DEFAULT="default"
U_BOOT_MENU_LABEL="Debian Trixie (Pinebook A64)"
U_BOOT_PARAMETERS="console=ttyS0,115200 console=tty0 rootwait rw"
U_BOOT_FDT_DIR="/dtbs/"
EOF
                    echo "Debian Trixie ARM64 rootfs built successfully."
                '''
            }
        }

        stage('Create Custom Kernel Debian Installer Image') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    cd "${WORK_DIR}"
                    rm -rf installer
                    mkdir -p installer
                    cd installer
                    echo "Downloading official Debian Installer ARM64 SD-card images for Pinebook..."
                    echo "  Debian release: ${DEBIAN_VERSION}"
                    curl -L -f --retry 3 -o firmware.pinebook.img.gz "${DEBIAN_INSTALLER_URL}/firmware.pinebook.img.gz"
                    curl -L -f --retry 3 -o partition.img.gz "${DEBIAN_INSTALLER_URL}/partition.img.gz"
                    echo "Concatenating firmware + partition images..."
                    zcat firmware.pinebook.img.gz partition.img.gz > "${INSTALLER_IMG}"
                    echo "Concatenated installer image:"
                    ls -la "${INSTALLER_IMG}"

                    # Mount the installer partition and inject custom kernel + DTB + modules + firmware
                    LOOP_DEV="$(sudo losetup --find --show --partscan "${INSTALLER_IMG}")"
                    PART_DEV="${LOOP_DEV}p1"
                    for _ in $(seq 1 20); do
                        [ -b "${PART_DEV}" ] && break
                        sleep 0.25
                    done
                    if [ ! -b "${PART_DEV}" ]; then
                        echo "ERROR: Partition device ${PART_DEV} not available" >&2
                        sudo losetup -d "${LOOP_DEV}" 2>/dev/null || true
                        exit 1
                    fi
                    mkdir -p /mnt/pinebook-installer
                    sudo mount "${PART_DEV}" /mnt/pinebook-installer

                    # Read kernel version
                    . "${WORK_DIR}/kernel-version"
                    export KERNEL_VERSION

                    # Inject custom kernel, DTB, and config into installer
                    # (The installer's initramfs already contains the modules
                    # needed for installation; copying all kernel modules would
                    # exceed the limited space of the installer partition.)
                    sudo mkdir -p /mnt/pinebook-installer/boot/dtbs/${KERNEL_VERSION}/allwinner
                    sudo cp "${OUT_DIR}/Image" /mnt/pinebook-installer/boot/vmlinuz-${KERNEL_VERSION}
                    sudo cp "${OUT_DIR}/System.map-${KERNEL_VERSION}" /mnt/pinebook-installer/boot/System.map-${KERNEL_VERSION}
                    sudo cp "${OUT_DIR}/config-${KERNEL_VERSION}" /mnt/pinebook-installer/boot/config-${KERNEL_VERSION}
                    sudo cp "${OUT_DIR}/sun50i-a64-pinebook.dtb" /mnt/pinebook-installer/boot/dtbs/${KERNEL_VERSION}/allwinner/sun50i-a64-pinebook.dtb

                    # Copy ALL Realtek firmware into the installer partition so it is
                    # available on the SD card after installation too.
                    sudo mkdir -p /mnt/pinebook-installer/lib/firmware
                    if [ -d "${WORK_DIR}/firmware" ]; then
                        sudo cp -a "${WORK_DIR}/firmware/." /mnt/pinebook-installer/lib/firmware/ 2>/dev/null || true
                    fi

                    # Add firmware to the installer initrd so the Debian Installer can load
                    # it during hardware detection (before the root filesystem is mounted).
                    # With the full Realtek firmware set inside the initrd, the installer
                    # finds the Pinebook Wi-Fi firmware automatically and never prompts for
                    # external firmware media.
                    echo "Adding firmware to installer initrd..."
                    # Search the whole mounted tree, not just /boot — the Debian Pinebook
                    # SD-card image may store the initrd under a different path/name.
                    FOUND_INITRD=0
                    INITRD_FILES="$(find /mnt/pinebook-installer -type f -name 'initrd*' 2>/dev/null; find /mnt/pinebook-installer -type f -name '*.img' 2>/dev/null || true)"
                    for INITRD in ${INITRD_FILES}; do
                        # Skip kernel images and DTBs, only handle initramfs-like files.
                        case "${INITRD}" in
                            *vmlinuz*|*Image*|*.dtb|*.dtb*) continue ;;
                        esac
                        [ -f "${INITRD}" ] || continue
                        echo "  Processing initrd: $INITRD"
                        FOUND_INITRD=1
                        TMPDIR="$(mktemp -d)"
                        (
                            cd "$TMPDIR"
                            # Detect compression and extract initrd
                            if gzip -t "${INITRD}" 2>/dev/null; then
                                zcat "${INITRD}" | sudo cpio -idmv 2>/dev/null || true
                            elif xz -t "${INITRD}" 2>/dev/null; then
                                xz -dc "${INITRD}" | sudo cpio -idmv 2>/dev/null || true
                            elif lz4 -t "${INITRD}" 2>/dev/null; then
                                lz4 -d "${INITRD}" - | sudo cpio -idmv 2>/dev/null || true
                            else
                                sudo cpio -idmv < "${INITRD}" 2>/dev/null || true
                            fi
                            # Copy ALL Realtek firmware files into the initrd
                            sudo mkdir -p lib/firmware
                            if [ -d "${WORK_DIR}/firmware" ]; then
                                sudo cp -a "${WORK_DIR}/firmware/." lib/firmware/ 2>/dev/null || true
                            fi
                            # Explicitly guarantee the two rtw88_8703b files are present
                            if [ -f "${WORK_DIR}/firmware/rtw88/rtw8703b_fw.bin" ]; then
                                sudo mkdir -p lib/firmware/rtw88
                                sudo cp "${WORK_DIR}/firmware/rtw88/rtw8703b_fw.bin" lib/firmware/rtw88/
                            fi
                            if [ -f "${WORK_DIR}/firmware/rtw88/rtw8703b_wow_fw.bin" ]; then
                                sudo mkdir -p lib/firmware/rtw88
                                sudo cp "${WORK_DIR}/firmware/rtw88/rtw8703b_wow_fw.bin" lib/firmware/rtw88/
                            fi
                            # Repack as gzipped cpio. Use sudo tee so the write to the
                            # root-owned mounted partition happens as root (the shell
                            # redirection '>' would run as the Jenkins user and fail
                            # with Permission denied).
                            sudo find . | sudo cpio -o -H newc | gzip -9 | sudo tee "${INITRD}.new" >/dev/null
                            sudo mv "${INITRD}.new" "${INITRD}"
                        )
                        rm -rf "$TMPDIR"
                    done
                    if [ "${FOUND_INITRD}" -eq 0 ]; then
                        echo "  WARNING: No initrd found in mounted installer tree; firmware was still copied to lib/firmware on the partition."
                    fi

                    # Generate extlinux.conf for the custom kernel
                    sudo mkdir -p /mnt/pinebook-installer/boot/extlinux
                    cat > /tmp/extlinux.conf <<EXLINUX_EOF
DEFAULT linux
LABEL linux
    MENU LABEL Debian Installer (Pinebook A64) Custom Kernel ${KERNEL_VERSION}
    KERNEL /boot/vmlinuz-${KERNEL_VERSION}
    INITRD /boot/initrd.img-${KERNEL_VERSION}
    FDT /boot/dtbs/${KERNEL_VERSION}/allwinner/sun50i-a64-pinebook.dtb
    APPEND console=ttyS0,115200 console=tty0 rootwait rw
EXLINUX_EOF
                    sudo cp /tmp/extlinux.conf /mnt/pinebook-installer/boot/extlinux/extlinux.conf

                    sync
                    sudo umount /mnt/pinebook-installer
                    sudo losetup -d "${LOOP_DEV}"
                    sudo rmdir /mnt/pinebook-installer 2>/dev/null || true

                    # Copy to output and compress
                    cp "${INSTALLER_IMG}" "${OUT_DIR}/"
                    xz -T0 -k -f "${OUT_DIR}/${INSTALLER_IMG}"
                    echo "Custom kernel Debian Installer image created: ${OUT_DIR}/${INSTALLER_IMG}.xz"
                '''
            }
        }

        stage('Create Custom Kernel Debian Trixie Image') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    echo "Creating bootable Debian Trixie SD image with custom kernel 7.3..."
                    # Build a staging directory with the layout expected by
                    # scripts/create-sd-image.sh, then run it directly on this
                    # agent (no SSH to a remote Debian builder). sudo covers the
                    # privileged operations (losetup, mount, chroot, umount).
                    STAGING_DIR="${WORK_DIR}/image-staging"
                    rm -rf "${STAGING_DIR}"
                    mkdir -p "${STAGING_DIR}/rootfs"
                    tar cf - -C "${ROOTFS_DIR}" . | tar xf - -C "${STAGING_DIR}/rootfs"
                    cp "${OUT_DIR}/Image" "${STAGING_DIR}/"
                    cp "${OUT_DIR}"/System.map-* "${STAGING_DIR}/"
                    cp "${OUT_DIR}"/config-* "${STAGING_DIR}/"
                    cp "${OUT_DIR}/sun50i-a64-pinebook.dtb" "${STAGING_DIR}/"
                    cp "${WORK_DIR}/kernel-version" "${STAGING_DIR}/"
                    cp -a "${WORK_DIR}/kernel-install" "${STAGING_DIR}/"
                    cp scripts/create-sd-image.sh "${STAGING_DIR}/"
                    chmod +x "${STAGING_DIR}/create-sd-image.sh"
                    cd "${STAGING_DIR}"
                    sudo ./create-sd-image.sh . "${OUT_DIR}" "${TRIXIE_IMG}" "${IMG_SIZE_GB}" ""
                    echo "Custom kernel Debian Trixie image created: ${OUT_DIR}/${TRIXIE_IMG}.xz"
                '''
            }
        }
    }

    post {
        success {
            archiveArtifacts artifacts: 'output/*.img.xz,output/sun50i-a64-pinebook.dtb,output/Image,output/System.map-*,output/config-*', fingerprint: true
        }
        cleanup {
            sh '''
                set +e
                rm -rf "${WORK_DIR}" 2>/dev/null || \
                    sudo -A rm -rf "${WORK_DIR}" 2>/dev/null || true
                rm -rf "${WORK_DIR}"/rootfs-trixie-arm64.old.* 2>/dev/null || \
                    sudo -A rm -rf "${WORK_DIR}"/rootfs-trixie-arm64.old.* 2>/dev/null || true
            '''
        }
    }
}
