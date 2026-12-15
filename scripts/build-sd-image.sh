#!/usr/bin/env bash
#
# build-sd-image.sh
#
# Downloads a pinebook-image-files tarball from a Jenkins build, creates a
# bootable SD card image (.img.xz) on a Debian builder via SSH, and downloads
# the result back so it can be flashed with Balena Etcher.
#
# Usage:
#   ./scripts/build-sd-image.sh <jenkins-build-number> [tarball-name] [debian-builder]
#
# Examples:
#   ./scripts/build-sd-image.sh 30
#   ./scripts/build-sd-image.sh 30 pinebook-image-files-26.12.15.tar.gz guillem@192.168.1.5
#
# Requirements:
#   - curl, scp, ssh available locally
#   - Debian builder has passwordless sudo
#   - Jenkins build artifacts must be publicly accessible
#
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <jenkins-build-number> [tarball-name] [debian-builder]" >&2
    echo "  Example: $0 30 pinebook-image-files-26.12.15.tar.gz guillem@192.168.1.4" >&2
    exit 1
fi

BUILD_NUMBER="$1"
TARBALL_NAME="${2:-pinebook-image-files-26.12.15.tar.gz}"
DEBIAN_BUILDER="${3:-guillem@192.168.1.4}"
JENKINS_URL="${JENKINS_URL:-https://jenkins.tatsukai.com}"
JOB_NAME="${JOB_NAME:-Pinebook-Pine64}"
OUTPUT_DIR="${OUTPUT_DIR:-$(pwd)/output}"
REMOTE_DIR="/tmp/pinebook-build-${BUILD_NUMBER}"
# Extract version from tarball name: pinebook-image-files-YY.MM.DD.tar.gz -> YY.MM.DD
VERSION="$(echo "${TARBALL_NAME}" | sed -n 's/.*pinebook-image-files-\([0-9][0-9]\.[0-9][0-9]\.[0-9][0-9]\)\.tar\.gz/\1/p')"
if [ -z "${VERSION}" ]; then
    VERSION="$(date +%y.%m.%d)"
fi
IMG_NAME="pinebook-trixie-arm64-${VERSION}.img"

mkdir -p "${OUTPUT_DIR}"

echo "=== Build SD image from Jenkins build ${BUILD_NUMBER} ==="
echo "Tarball: ${TARBALL_NAME}"
echo "Debian builder: ${DEBIAN_BUILDER}"
echo "Output dir: ${OUTPUT_DIR}"
echo

# ---------------------------------------------------------------------------
# 1. Download the tarball from Jenkins artifacts to local output/
# ---------------------------------------------------------------------------
echo "[1/6] Downloading tarball from Jenkins..."
TARBALL_URL="${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/${TARBALL_NAME}"
if ! curl -fsSL -o "${OUTPUT_DIR}/${TARBALL_NAME}" "${TARBALL_URL}"; then
    echo "ERROR: Failed to download ${TARBALL_URL}" >&2
    echo "Check that the build number and tarball name are correct." >&2
    exit 1
fi
echo "  Downloaded: ${OUTPUT_DIR}/${TARBALL_NAME} ($(du -h "${OUTPUT_DIR}/${TARBALL_NAME}" | cut -f1))"

# ---------------------------------------------------------------------------
# 2. Copy tarball and create-sd-image.sh to the Debian builder
# ---------------------------------------------------------------------------
echo "[2/6] Copying files to Debian builder..."
ssh -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}" "mkdir -p ${REMOTE_DIR}"
scp -o StrictHostKeyChecking=no "${OUTPUT_DIR}/${TARBALL_NAME}" "${DEBIAN_BUILDER}:${REMOTE_DIR}/"
scp -o StrictHostKeyChecking=no scripts/create-sd-image.sh "${DEBIAN_BUILDER}:${REMOTE_DIR}/create-sd-image.sh"
echo "  Files copied to ${DEBIAN_BUILDER}:${REMOTE_DIR}"

# ---------------------------------------------------------------------------
# 3. Extract and run create-sd-image.sh on the Debian builder
# ---------------------------------------------------------------------------
echo "[3/6] Creating bootable SD image on Debian builder..."
ssh -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}" \
    "set -e && \\
     cd ${REMOTE_DIR} && \\
     tar xzf ${TARBALL_NAME} && \\
     chmod +x create-sd-image.sh && \\
     sudo ./create-sd-image.sh . . '${IMG_NAME}' 6 '' && \\
     sudo chown -R \$(id -u):\$(id -g) ."
echo "  Image created on builder"

# ---------------------------------------------------------------------------
# 4. Download the resulting .img.xz back to local output/
# ---------------------------------------------------------------------------
echo "[4/6] Downloading .img.xz from Debian builder..."
IMG_XZ="${IMG_NAME}.xz"
scp -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}:${REMOTE_DIR}/${IMG_XZ}" "${OUTPUT_DIR}/"
echo "  Downloaded: ${OUTPUT_DIR}/${IMG_XZ} ($(du -h "${OUTPUT_DIR}/${IMG_XZ}" | cut -f1))"

# ---------------------------------------------------------------------------
# 5. Clean up remote directory
# ---------------------------------------------------------------------------
echo "[5/6] Cleaning up remote directory..."
ssh -o StrictHostKeyChecking=no "${DEBIAN_BUILDER}" "rm -rf ${REMOTE_DIR}" || true
echo "  Remote directory cleaned"

# ---------------------------------------------------------------------------
# 6. Done
# ---------------------------------------------------------------------------
echo
echo "=== Done ==="
echo "Bootable SD image ready: ${OUTPUT_DIR}/${IMG_XZ}"
echo
echo "To flash with Balena Etcher:"
echo "  1. Select ${OUTPUT_DIR}/${IMG_XZ}"
echo "  2. Select your microSD card"
echo "  3. Click Flash"
echo
echo "To flash with dd:"
echo "  xz -d ${OUTPUT_DIR}/${IMG_XZ}"
echo "  sudo dd if=${OUTPUT_DIR}/${IMG_NAME} of=/dev/<sdX> bs=4M status=progress conv=fsync"
