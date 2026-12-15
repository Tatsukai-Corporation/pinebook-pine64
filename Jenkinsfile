// Jenkins pipeline for the Pine64 PineBook (Allwinner A64, 2017).
//
// Cross-compiles an arm64 Linux kernel (network + panel drivers + Device Tree),
// builds a Debian Trixie arm64 rootfs with mmdebstrap, and assembles a bootable
// microSD card image (.img.xz) ready to flash.
//
// Required on the Jenkins agent (label 'debian-builder', root or passwordless sudo
// for mount/losetup/chroot):
//   git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd
//   device-tree-compiler mmdebstrap mkfs.ext4 parted u-boot-tools
//   gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static binfmt-support
//
// Parameters:
//   KERNEL_REPO   kernel git repository (default: torvalds/linux)
//   KERNEL_REF    tag/branch/commit to build (default: v7.3)
//   UBOOT_SPL_BIN optional path to u-boot-sunxi-with-spl.bin to flash at sector 8 KiB
//   IMG_SIZE_GB   size of the .img in GB (default: 6)
//   INCLUDE_MATE  install minimal MATE desktop + LightDM (default: true)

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
            name: 'KERNEL_REPO',
            defaultValue: 'https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git',
            description: 'Linux kernel Git repository'
        )
        string(
            name: 'KERNEL_REF',
            defaultValue: 'v7.3',
            description: 'Kernel tag, branch or commit (e.g. v7.3, v6.12, master)'
        )
        string(
            name: 'UBOOT_SPL_BIN',
            defaultValue: '',
            description: 'Optional path to u-boot-sunxi-with-spl.bin on the agent (flashed at sector 8 KiB)'
        )
        string(
            name: 'IMG_SIZE_GB',
            defaultValue: '6',
            description: 'Size of the bootable .img in GB'
        )
        booleanParam(
            name: 'INCLUDE_MATE',
            defaultValue: true,
            description: 'Include minimal MATE desktop + LightDM in the rootfs'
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
        IMG_NAME = "pinebook-trixie-arm64-${VERSION}.img"
        // Tools installed by scripts/install-build-tools.sh live under
        // .pinebook-tools/extracted/. Prepend them to PATH so every stage
        // can find them (the script's own PATH export doesn't persist across
        // Jenkins stages).
        PATH = "${env.WORKSPACE}/.pinebook-tools/extracted/usr/bin:${env.WORKSPACE}/.pinebook-tools/extracted/usr/sbin:${env.PATH}"
        // Shared libraries needed by the manually installed gcc / cross-gcc
        // (e.g. libisl.so.23 for cc1). LD_LIBRARY_PATH exported by the
        // install script doesn't persist across stages either.
        LD_LIBRARY_PATH = "${env.WORKSPACE}/.pinebook-tools/extracted/usr/lib/x86_64-linux-gnu:${env.WORKSPACE}/.pinebook-tools/extracted/usr/lib"
        // C headers needed by the manually installed gcc (e.g. sys/types.h
        // from libc6-dev). C_INCLUDE_PATH / CPATH exported by the install
        // script don't persist across stages either.
        C_INCLUDE_PATH = "${env.WORKSPACE}/.pinebook-tools/extracted/usr/include"
        CPATH = "${env.WORKSPACE}/.pinebook-tools/extracted/usr/include"
        // Expose pipeline parameters as environment variables so they are
        // visible inside single-quoted sh '''...''' blocks (Groovy does not
        // interpolate ${params.X} there, but exported env vars reach bash).
        KERNEL_REF = "${params.KERNEL_REF}"
        KERNEL_REPO = "${params.KERNEL_REPO}"
        IMG_SIZE_GB = "${params.IMG_SIZE_GB}"
        INCLUDE_MATE = "${params.INCLUDE_MATE}"
        UBOOT_SPL_BIN = "${params.UBOOT_SPL_BIN}"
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
                    REQUIRED_CMDS="aarch64-linux-gnu-gcc dtc mmdebstrap mkfs.ext4 parted"
                    MISSING=""
                    for cmd in ${REQUIRED_CMDS}; do
                        if ! command -v "${cmd}" >/dev/null 2>&1; then
                            if [ ! -x "/usr/sbin/${cmd}" ] && [ ! -x "/sbin/${cmd}" ]; then
                                MISSING="${MISSING} ${cmd}"
                            fi
                        fi
                    done
                    if [ -n "${MISSING}" ]; then
                        echo "ERROR: Missing tools on Jenkins agent:${MISSING}"
                        echo "Install them on the agent with:"
                        echo "  apt-get update && apt-get install -y git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd device-tree-compiler mmdebstrap mkfs.ext4 parted u-boot-tools gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static binfmt-support"
                        echo "Or run: ./scripts/install-build-tools.sh"
                        exit 1
                    fi
                '''
            }
        }

        stage('Fetch Kernel Source') {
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

        stage('Configure Kernel (ARM64 + Network + Panel)') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    # Host compiler (HOSTCC) needs C headers for host tools like fixdep.
                    # The manually extracted libc6-dev headers live under
                    # .pinebook-tools/extracted/usr/include (and possibly the
                    # multiarch subdir). Export C_INCLUDE_PATH / CPATH so make
                    # defconfig can find sys/types.h etc.
                    export C_INCLUDE_PATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    export CPATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    cd "${SRC_DIR}"
                    make mrproper
                    make ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" defconfig
                    # Allwinner A64 SoC, regulators and panel/video output
                    scripts/config --enable CONFIG_ARCH_SUNXI
                    scripts/config --enable CONFIG_DRM_SUN4I
                    scripts/config --module CONFIG_DRM_ANALOGIX_ANX6345
                    scripts/config --module CONFIG_DRM_PANEL_SIMPLE
                    scripts/config --module CONFIG_PWM_SUN4I
                    scripts/config --enable CONFIG_BACKLIGHT_PWM
                    scripts/config --enable CONFIG_REGULATOR_AXP20X
                    # Wireless stack, Realtek network drivers and firmware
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
                    scripts/config --module CONFIG_RTW88_8723CS
                    scripts/config --module CONFIG_RTW88_8703B
                    scripts/config --module CONFIG_RTW88_8723DE
                    scripts/config --module CONFIG_RTW88_8821CE
                    scripts/config --module CONFIG_RTW88_8822BE
                    scripts/config --module CONFIG_RTW88_8822CE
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

        stage('Cross-Compile Kernel, Modules & DTB') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    # Host compiler (HOSTCC) needs C headers for host tools.
                    export C_INCLUDE_PATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    export CPATH="${WORKSPACE}/.pinebook-tools/extracted/usr/include:${WORKSPACE}/.pinebook-tools/extracted/usr/include/x86_64-linux-gnu:/usr/include/x86_64-linux-gnu:/usr/include"
                    cd "${SRC_DIR}"
                    NPROC="$(nproc)"
                    KVER="$(make -s kernelrelease ARCH="${ARCH}")"
                    make -j"${NPROC}" ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" \\
                        Image modules allwinner/sun50i-a64-pinebook.dtb
                    # Install modules into a staging dir (no root needed with INSTALL_MOD_PATH,
                    # and no debhelper/libssl build dependencies unlike bindeb-pkg).
                    make -j"${NPROC}" ARCH="${ARCH}" CROSS_COMPILE="${CROSS_COMPILE}" \\
                        INSTALL_MOD_PATH="${WORK_DIR}/kernel-install" modules_install
                    cp arch/arm64/boot/Image "${OUT_DIR}/Image"
                    cp arch/arm64/boot/dts/allwinner/sun50i-a64-pinebook.dtb "${OUT_DIR}/sun50i-a64-pinebook.dtb"
                    cp System.map "${OUT_DIR}/System.map-${KVER}"
                    cp .config "${OUT_DIR}/config-${KVER}"
                    echo "KERNEL_VERSION=${KVER}" > "${WORK_DIR}/kernel-version"
                '''
            }
        }

        stage('Build Debian Trixie ARM64 RootFS') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    # Remove any previous rootfs. Build #10 (before --mode=unshare)
                    # left root-owned files that the Jenkins user cannot delete,
                    # and sudo -A has no askpass in Jenkins context. Try rm first;
                    # if it fails, move the directory aside (rename only needs
                    # write permission on the parent directory, which Jenkins has)
                    # and create a fresh rootfs.
                    if [ -d "${ROOTFS_DIR}" ]; then
                        rm -rf "${ROOTFS_DIR}" 2>/dev/null || \
                            mv "${ROOTFS_DIR}" "${ROOTFS_DIR}.old.$(date +%s)" 2>/dev/null || true
                    fi
                    mkdir -p "${ROOTFS_DIR}"
                    BASE_PKGS="systemd,udev,initramfs-tools,ca-certificates,locales,console-setup,kbd,sudo"
                    if [ "${INCLUDE_MATE}" = "true" ]; then
                        DESKTOP_PKGS=",xorg,mate-desktop-environment-core,mate-themes,mate-icon-theme,network-manager,network-manager-applet,rfkill,iw,wpasupplicant,u-boot-menu"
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
                    # mmdebstrap --mode=unshare creates files owned by root
                    # inside the user namespace; on the host they may not be
                    # writable by the Jenkins user. Fix ownership so the
                    # subsequent file edits succeed. sudo -A is used because
                    # the Jenkins agent has no passwordless sudo in Jenkins
                    # context; if sudo -A is not available, chown fails
                    # silently and the following writes will surface the real
                    # error.
                    sudo -A chown -R "$(id -u):$(id -g)" "${ROOTFS_DIR}" 2>/dev/null || true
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
                    # Enable NetworkManager and u-boot-menu with panel + serial console output
                    mkdir -p "${ROOTFS_DIR}/etc/default"
                    cat <<'EOF' > "${ROOTFS_DIR}/etc/default/u-boot"
U_BOOT_ALTERNATIVES="default recovery"
U_BOOT_DEFAULT="default"
U_BOOT_MENU_LABEL="Debian Trixie (Pinebook A64)"
U_BOOT_PARAMETERS="console=ttyS0,115200 console=tty0 rootwait rw"
U_BOOT_FDT_DIR="/dtbs/"
EOF
                '''
            }
        }

        stage('Create Bootable SD Image') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    # Test whether losetup can actually attach loop devices to
                    # files. Some agents (macOS, containers without
                    # CAP_SYS_ADMIN) have losetup installed but cannot set up
                    # loop devices. Create a small test file and try to attach
                    # it; if that fails, fall back to the tarball path.
                    LOOP_TEST_IMG="${WORK_DIR}/loop-test.img"
                    truncate -s 1M "${LOOP_TEST_IMG}" 2>/dev/null || true
                    TEST_LOOP="$(losetup --find --show "${LOOP_TEST_IMG}" 2>/dev/null)" || TEST_LOOP=""
                    if [ -n "${TEST_LOOP}" ]; then
                        losetup -d "${TEST_LOOP}" 2>/dev/null || true
                        rm -f "${LOOP_TEST_IMG}"
                        LOOP_AVAILABLE=1
                    else
                        rm -f "${LOOP_TEST_IMG}"
                        LOOP_AVAILABLE=0
                    fi
                    if [ "${LOOP_AVAILABLE}" -eq 1 ] \
                       && command -v mkfs.ext4 >/dev/null 2>&1 \
                       && command -v mount >/dev/null 2>&1; then
                        echo "Creating bootable SD image locally..."
                        IMG_PATH="${OUT_DIR}/${IMG_NAME}"
                        MNT_DIR="${WORK_DIR}/mnt-root"
                        mkdir -p "${MNT_DIR}"
                        rm -f "${IMG_PATH}"
                        truncate -s "${IMG_SIZE_GB}G" "${IMG_PATH}"
                        # msdos partition table, first 16 MiB left free for U-Boot/SPL
                        parted -s "${IMG_PATH}" mklabel msdos
                        parted -s "${IMG_PATH}" mkpart primary ext4 16MiB 100%
                        LOOP_DEV="$(losetup --find --show --partscan "${IMG_PATH}")"
                        cleanup() {
                            set +e
                            mountpoint -q "${MNT_DIR}/dev/pts" && umount -lf "${MNT_DIR}/dev/pts"
                            mountpoint -q "${MNT_DIR}/dev" && umount -lf "${MNT_DIR}/dev"
                            mountpoint -q "${MNT_DIR}/proc" && umount -lf "${MNT_DIR}/proc"
                            mountpoint -q "${MNT_DIR}/sys" && umount -lf "${MNT_DIR}/sys"
                            mountpoint -q "${MNT_DIR}" && umount -lf "${MNT_DIR}"
                            [ -n "${LOOP_DEV:-}" ] && losetup -d "${LOOP_DEV}" 2>/dev/null || true
                        }
                        trap cleanup EXIT
                        PART_DEV="${LOOP_DEV}p1"
                        for _ in $(seq 1 20); do
                            [ -b "${PART_DEV}" ] && break
                            sleep 0.25
                        done
                        mkfs.ext4 -F -L "debian-root" "${PART_DEV}"
                        mount "${PART_DEV}" "${MNT_DIR}"
                        cp -a "${ROOTFS_DIR}/." "${MNT_DIR}/"
                        # Install the compiled kernel directly into the image
                        . "${WORK_DIR}/kernel-version"
                        export KERNEL_VERSION
                        mkdir -p "${MNT_DIR}/boot/dtbs/${KERNEL_VERSION}/allwinner"
                        cp "${OUT_DIR}/Image" "${MNT_DIR}/boot/vmlinuz-${KERNEL_VERSION}"
                        cp "${OUT_DIR}/System.map-${KERNEL_VERSION}" "${MNT_DIR}/boot/System.map-${KERNEL_VERSION}"
                        cp "${OUT_DIR}/config-${KERNEL_VERSION}" "${MNT_DIR}/boot/config-${KERNEL_VERSION}"
                        cp -a "${WORK_DIR}/kernel-install/lib/modules/${KERNEL_VERSION}/." "${MNT_DIR}/lib/modules/${KERNEL_VERSION}/"
                        cp "${OUT_DIR}/sun50i-a64-pinebook.dtb" "${MNT_DIR}/boot/dtbs/${KERNEL_VERSION}/allwinner/sun50i-a64-pinebook.dtb"
                        mount --bind /dev "${MNT_DIR}/dev"
                        mount --bind /dev/pts "${MNT_DIR}/dev/pts"
                        mount -t proc proc "${MNT_DIR}/proc"
                        mount -t sysfs sys "${MNT_DIR}/sys"
                        chroot "${MNT_DIR}" /bin/bash -euo pipefail -c '
                            depmod -a "${KERNEL_VERSION}"
                            update-initramfs -c -k "${KERNEL_VERSION}"
                            systemctl enable NetworkManager
                            if [ -e /lib/systemd/system/lightdm.service ]; then
                                systemctl enable lightdm
                                systemctl set-default graphical.target
                            fi
                        '
                        ROOT_UUID="$(blkid -s UUID -o value "${PART_DEV}")"
                        cat <<EOF > "${MNT_DIR}/etc/fstab"
UUID=${ROOT_UUID}  /  ext4  errors=remount-ro,noatime  0  1
EOF
                        # Generate extlinux.conf manually (u-boot-update is not available as a Debian package)
                        mkdir -p "${MNT_DIR}/boot/extlinux"
                        cat > "${MNT_DIR}/boot/extlinux/extlinux.conf" <<EXLINUX_EOF
DEFAULT linux
LABEL linux
    MENU LABEL Debian Trixie (Pinebook A64) ${KERNEL_VERSION}
    KERNEL /boot/vmlinuz-${KERNEL_VERSION}
    INITRD /boot/initrd.img-${KERNEL_VERSION}
    FDT /boot/dtbs/${KERNEL_VERSION}/allwinner/sun50i-a64-pinebook.dtb
    APPEND console=ttyS0,115200 console=tty0 rootwait rw
EXLINUX_EOF
                        # Flash U-Boot + SPL at sector 8 KiB when a binary is provided
                        if [ -n "${UBOOT_SPL_BIN}" ] && [ -f "${UBOOT_SPL_BIN}" ]; then
                            dd if="${UBOOT_SPL_BIN}" of="${LOOP_DEV}" bs=1024 seek=8 conv=notrunc status=none
                        fi
                        sync
                        cleanup
                        trap - EXIT
                        xz -T0 -k -f "${IMG_PATH}"
                        echo "Bootable SD image created: ${IMG_PATH}.xz"
                    else
                        echo "losetup cannot set up loop devices — using Debian builder via SSH"
                        DEBIAN_BUILDER="guillem@192.168.1.4"
                        REMOTE_DIR="/tmp/pinebook-build-${BUILD_NUMBER}"
                        IMG_NAME_FINAL="pinebook-trixie-arm64-${VERSION}.img"

                        # Create a staging directory with the layout expected by
                        # scripts/create-sd-image.sh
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

                        # Copy everything to the Debian builder
                        ssh -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}" "mkdir -p ${REMOTE_DIR}"
                        scp -o StrictHostKeyChecking=no -r "${STAGING_DIR}/." "${DEBIAN_BUILDER}:${REMOTE_DIR}/"

                        # Run create-sd-image.sh on the Debian builder
                        ssh -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}" \
                            "set -e && \\
                             cd ${REMOTE_DIR} && \\
                             chmod +x create-sd-image.sh && \\
                             sudo ./create-sd-image.sh . . '${IMG_NAME_FINAL}' '${IMG_SIZE_GB}' '${UBOOT_SPL_BIN}' && \\
                             sudo chown -R \$(id -u):\$(id -g) ."

                        # Download the resulting .img.xz back to the agent
                        mkdir -p "${OUT_DIR}"
                        scp -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}:${REMOTE_DIR}/${IMG_NAME_FINAL}.xz" "${OUT_DIR}/"

                        # Clean up remote directory
                        ssh -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}" "rm -rf ${REMOTE_DIR}" || true

                        echo "Bootable SD image created: ${OUT_DIR}/${IMG_NAME_FINAL}.xz"
                    fi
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
                # Build #10 created root-owned files in rootfs-trixie-arm64
                # (mmdebstrap without --mode=unshare). Try plain rm first,
                # fall back to sudo -A for root-owned files.
                rm -rf "${WORK_DIR}" 2>/dev/null || \
                    sudo -A rm -rf "${WORK_DIR}" 2>/dev/null || true
                # Also clean up rootfs directories moved aside by the
                # Build RootFS stage (may contain root-owned files).
                rm -rf "${WORK_DIR}"/rootfs-trixie-arm64.old.* 2>/dev/null || \
                    sudo -A rm -rf "${WORK_DIR}"/rootfs-trixie-arm64.old.* 2>/dev/null || true
            '''
        }
    }
}
