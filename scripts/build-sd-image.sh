#!/usr/bin/env bash
#
# build-sd-image.sh
#
# Downloads the pinebook-image-files tarball from a Jenkins build to the local
# output/ directory and creates the bootable SD card image (.img.xz) locally
# using scripts/create-sd-image.sh (requires sudo for losetup/mount/chroot).
#
# The Jenkins pipeline (Jenkinsfile, "Create Bootable SD Image" stage) already
# builds and archives the .img.xz directly on the Jenkins agent — this script
# is only for manually reproducing the image from a downloaded artifact
# tarball on a local Linux machine with loop device access.
#
# Usage:
#   ./scripts/build-sd-image.sh <jenkins-build-number> [tarball-name]
#
# Examples:
#   ./scripts/build-sd-image.sh 30
#   ./scripts/build-sd-image.sh 30 pinebook-image-files-26.12.15.tar.gz
#
# Requirements:
#   - curl available locally
#   - sudo (passwordless) for losetup, mount, chroot
#   - Jenkins build artifacts must be publicly accessible
#
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <jenkins-build-number> [tarball-name]" >&2
    echo "  Example: $0 30 pinebook-image-files-26.12.15.tar.gz" >&2
    exit 1
fi

BUILD_NUMBER="$1"
TARBALL_NAME="${2:-pinebook-image-files-26.12.15.tar.gz}"
JENKINS_URL="${JENKINS_URL:-https://jenkins.tatsukai.com}"
JOB_NAME="${JOB_NAME:-Pinebook-Pine64}"
OUTPUT_DIR="${OUTPUT_DIR:-$(pwd)/output}"
WORK_DIR="${WORK_DIR:-$(pwd)/build-work}"

mkdir -p "${OUTPUT_DIR}" "${WORK_DIR}"

echo "=== Download SD image files from Jenkins build ${BUILD_NUMBER} ==="
echo "Tarball: ${TARBALL_NAME}"
echo "Output dir: ${OUTPUT_DIR}"
echo

# ---------------------------------------------------------------------------
# 1. Download the tarball from Jenkins artifacts to local output/
# ---------------------------------------------------------------------------
echo "[1/2] Downloading tarball from Jenkins..."
TARBALL_URL="${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/${TARBALL_NAME}"
if ! curl -fsSL -o "${OUTPUT_DIR}/${TARBALL_NAME}" "${TARBALL_URL}"; then
    echo "ERROR: Failed to download ${TARBALL_URL}" >&2
    echo "Check that the build number and tarball name are correct." >&2
    exit 1
fi
echo "  Downloaded: ${OUTPUT_DIR}/${TARBALL_NAME} ($(du -h "${OUTPUT_DIR}/${TARBALL_NAME}" | cut -f1))"

# ---------------------------------------------------------------------------
# 2. Extract tarball and create the bootable SD image locally
# ---------------------------------------------------------------------------
echo
echo "[2/2] Creating bootable SD image locally..."
STAGING_DIR="${WORK_DIR}/image-staging"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}/rootfs"
tar xzf "${OUTPUT_DIR}/${TARBALL_NAME}" -C "${STAGING_DIR}"
chmod +x "${STAGING_DIR}/create-sd-image.sh"
cd "${STAGING_DIR}"
sudo ./create-sd-image.sh . "${OUTPUT_DIR}" "pinebook-trixie-arm64-$(date +%y.%m.%d).img" 6

echo
echo "=== Done ==="
echo "Bootable SD image: ${OUTPUT_DIR}/pinebook-trixie-arm64-$(date +%y.%m.%d).img.xz"
echo "Flash with Balena Etcher or:"
echo "  sudo dd if=${OUTPUT_DIR}/pinebook-trixie-arm64-$(date +%y.%m.%d).img of=/dev/<sdX> bs=4M status=progress conv=fsync"
echo
echo "Artifact URLs from Jenkins build ${BUILD_NUMBER}:"
echo "  Tarball:   ${TARBALL_URL}"
echo "  Image:     ${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/Image"
echo "  DTB:       ${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/sun50i-a64-pinebook.dtb"
echo "  Config:    ${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/config-7.3.0"
echo "  System.map:${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/System.map-7.3.0"
