#!/usr/bin/env bash
#
# build-sd-image.sh
#
# Downloads the pinebook-image-files tarball from a Jenkins build to the local
# output/ directory. The tarball contains everything needed to create a
# bootable SD card image (.img.xz) using scripts/create-sd-image.sh on a
# Debian builder (guillem@192.168.1.4 or .5).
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

mkdir -p "${OUTPUT_DIR}"

echo "=== Download SD image files from Jenkins build ${BUILD_NUMBER} ==="
echo "Tarball: ${TARBALL_NAME}"
echo "Output dir: ${OUTPUT_DIR}"
echo

# ---------------------------------------------------------------------------
# 1. Download the tarball from Jenkins artifacts to local output/
# ---------------------------------------------------------------------------
echo "[1/1] Downloading tarball from Jenkins..."
TARBALL_URL="${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/${TARBALL_NAME}"
if ! curl -fsSL -o "${OUTPUT_DIR}/${TARBALL_NAME}" "${TARBALL_URL}"; then
    echo "ERROR: Failed to download ${TARBALL_URL}" >&2
    echo "Check that the build number and tarball name are correct." >&2
    exit 1
fi
echo "  Downloaded: ${OUTPUT_DIR}/${TARBALL_NAME} ($(du -h "${OUTPUT_DIR}/${TARBALL_NAME}" | cut -f1))"

# ---------------------------------------------------------------------------
# 2. Print next steps
# ---------------------------------------------------------------------------
echo
echo "=== Next steps ==="
echo "1. Copy the tarball to a Debian builder (guillem@192.168.1.4 or .5):"
echo "   scp ${OUTPUT_DIR}/${TARBALL_NAME} guillem@192.168.1.4:/tmp/"
echo
echo "2. Create the bootable SD image on the builder:"
echo "   ssh guillem@192.168.1.4 'cd /tmp && tar xzf ${TARBALL_NAME} && sudo ./create-sd-image.sh . . pinebook-trixie-arm64-$(date +%y.%m.%d).img 6'"
echo
echo "3. Download the resulting .img.xz back to your Mac:"
echo "   scp guillem@192.168.1.4:/tmp/pinebook-trixie-arm64-$(date +%y.%m.%d).img.xz ${OUTPUT_DIR}/"
echo
echo "4. Flash with Balena Etcher:"
echo "   xz -d ${OUTPUT_DIR}/pinebook-trixie-arm64-$(date +%y.%m.%d).img.xz"
echo "   # Then select the .img in Balena Etcher"
echo
echo "Artifact URLs from Jenkins build ${BUILD_NUMBER}:"
echo "  Tarball:   ${TARBALL_URL}"
echo "  Image:     ${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/Image"
echo "  DTB:       ${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/sun50i-a64-pinebook.dtb"
echo "  Config:    ${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/config-7.3.0"
echo "  System.map:${JENKINS_URL}/job/${JOB_NAME}/${BUILD_NUMBER}/artifact/output/System.map-7.3.0"
