// Jenkins pipeline for the Pine64 PineBook (Allwinner A64, 2017).
//
// Downloads the official Debian Installer ARM64 SD-card images for Pinebook,
// concatenates them, optionally injects a preseed for automated MATE desktop
// installation, and produces a bootable .img.xz ready to flash with Balena
// Etcher or dd.
//
// The Pinebook only boots via SD card. The resulting image contains the
// official Debian text-based installer. Boot the Pinebook from this SD card,
// run the text-based installation, and MATE will be available for selection
// (pre-selected when INCLUDE_MATE=true).
//
// Reference: https://wiki.debian.org/InstallingDebianOn/PINE64/Pinebook
//
// Required on the Jenkins agent (label 'debian-builder', root or passwordless
// sudo for mount/losetup):
//   curl xz-utils parted u-boot-tools losetup
//
// Parameters:
//   DEBIAN_VERSION  Debian release for the installer (default: trixie)
//   IMG_SIZE_GB     Size hint for the output .img in GB (must be below 15 for 16 GB SD cards)
//   INCLUDE_MATE    Pre-select MATE desktop in the installer preseed (default: true)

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
            name: 'DEBIAN_VERSION',
            defaultValue: 'trixie',
            description: 'Debian release for the installer (trixie, bookworm, etc.)'
        )
        string(
            name: 'IMG_SIZE_GB',
            defaultValue: '4',
            description: 'Size hint for the output .img in GB (must be below 15 for 16 GB SD cards)'
        )
        booleanParam(
            name: 'INCLUDE_MATE',
            defaultValue: true,
            description: 'Pre-select MATE desktop in the installer preseed'
        )
    }

    environment {
        // CalVer versioning (YY.MM.DD daily build) — no SemVer, no 'v' prefix
        VERSION = "${env.BUILD_NUMBER ? new java.text.SimpleDateFormat('yy.MM.dd').format(new Date()) : 'dev'}"
        WORK_DIR = "${env.WORKSPACE}/build-work"
        OUT_DIR = "${env.WORKSPACE}/output"
        IMG_NAME = "pinebook-debian-installer-arm64-${VERSION}.img"
        DEBIAN_INSTALLER_URL = "https://deb.debian.org/debian/dists/${DEBIAN_VERSION}/main/installer-arm64/current/images/netboot/SD-card-images"
        // Expose pipeline parameters as environment variables so they are
        // visible inside single-quoted sh '''...''' blocks.
        DEBIAN_VERSION = "${params.DEBIAN_VERSION}"
        IMG_SIZE_GB = "${params.IMG_SIZE_GB}"
        INCLUDE_MATE = "${params.INCLUDE_MATE}"
    }

    stages {
        stage('Prepare Workspace') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    mkdir -p "${WORK_DIR}" "${OUT_DIR}"
                '''
            }
        }

        stage('Check Required Tools') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    REQUIRED_CMDS="curl xz losetup parted mount"
                    MISSING=""
                    for cmd in ${REQUIRED_CMDS}; do
                        if ! command -v "${cmd}" >/dev/null 2>&1; then
                            MISSING="${MISSING} ${cmd}"
                        fi
                    done
                    if [ -n "${MISSING}" ]; then
                        echo "ERROR: Missing tools on Jenkins agent:${MISSING}"
                        echo "Install them on the agent with:"
                        echo "  apt-get update && apt-get install -y curl xz-utils parted util-linux mount"
                        exit 1
                    fi
                '''
            }
        }

        stage('Download Debian Installer Images') {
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
                    echo "  URL: ${DEBIAN_INSTALLER_URL}"
                    curl -L -f --retry 3 -o firmware.pinebook.img.gz "${DEBIAN_INSTALLER_URL}/firmware.pinebook.img.gz"
                    curl -L -f --retry 3 -o partition.img.gz "${DEBIAN_INSTALLER_URL}/partition.img.gz"
                    echo "Download complete."
                    ls -la
                '''
            }
        }

        stage('Prepare Bootable Installer Image') {
            steps {
                sh '''
                    set -euo pipefail
                    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
                    cd "${WORK_DIR}/installer"
                    echo "Concatenating firmware + partition images..."
                    zcat firmware.pinebook.img.gz partition.img.gz > "${IMG_NAME}"
                    echo "Concatenated image:"
                    ls -la "${IMG_NAME}"
                    echo "Image size: $(stat -c%s "${IMG_NAME}") bytes"

                    # Inject preseed.cfg for automated MATE desktop selection
                    if [ "${INCLUDE_MATE}" = "true" ]; then
                        echo "Injecting preseed.cfg for MATE desktop installation..."
                        LOOP_DEV="$(sudo losetup --find --show --partscan "${IMG_NAME}")"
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
                        mount "${PART_DEV}" /mnt/pinebook-installer
                        cp "${WORKSPACE}/preseed/pinebook-preseed.cfg" /mnt/pinebook-installer/preseed.cfg
                        sync
                        umount /mnt/pinebook-installer
                        rmdir /mnt/pinebook-installer
                        sudo losetup -d "${LOOP_DEV}"
                        echo "Preseed injected successfully."
                    fi

                    # Copy to output directory
                    cp "${IMG_NAME}" "${OUT_DIR}/"

                    # Compress the image with xz
                    echo "Compressing image with xz..."
                    xz -T0 -k -f "${OUT_DIR}/${IMG_NAME}"
                    echo "Bootable Debian installer image created: ${OUT_DIR}/${IMG_NAME}.xz"
                    ls -la "${OUT_DIR}/"
                '''
            }
        }
    }

    post {
        success {
            archiveArtifacts artifacts: 'output/*.img.xz', fingerprint: true
        }
        cleanup {
            sh '''
                set +e
                rm -rf "${WORK_DIR}" 2>/dev/null || true
            '''
        }
    }
}
