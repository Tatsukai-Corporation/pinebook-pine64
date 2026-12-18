#!/usr/bin/env bash
#
# install-build-tools.sh
#
# Installs the build tools required by the PineBook Jenkins pipeline.
# Tries sudo first; if unavailable, downloads .deb packages and extracts
# them to a local tools directory (no root required).
#
# Required tools:
#   aarch64-linux-gnu-gcc  dtc  mmdebstrap  mkfs.ext4  parted
#
set -euo pipefail

TOOLS_DIR="${WORKSPACE:-$(pwd)}/.pinebook-tools"
EXTRACT_DIR="${TOOLS_DIR}/extracted"
REQUIRED_CMDS="aarch64-linux-gnu-gcc dtc mmdebstrap mkfs.ext4 parted proot qemu-aarch64-static"

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"

# ---------------------------------------------------------------------------
# Helper: check if all required tools are available
# ---------------------------------------------------------------------------
tools_available() {
    local missing=0
    for cmd in ${REQUIRED_CMDS}; do
        if command -v "${cmd}" >/dev/null 2>&1; then
            continue
        elif [ -x "/usr/sbin/${cmd}" ]; then
            continue
        elif [ -x "/sbin/${cmd}" ]; then
            continue
        else
            echo "  MISSING: ${cmd}"
            missing=1
        fi
    done
    return ${missing}
}

# ---------------------------------------------------------------------------
# Helper: try sudo-based install
# ---------------------------------------------------------------------------
try_sudo_install() {
    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
        return 0
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        SUDO="sudo -n"
        return 0
    elif command -v sudo >/dev/null 2>&1 && sudo -A true 2>/dev/null; then
        SUDO="sudo -A"
        return 0
    fi
    return 1
}

# ---------------------------------------------------------------------------
# Helper: download + extract .deb packages without sudo
# ---------------------------------------------------------------------------
manual_install() {
    echo "No root or passwordless sudo available; downloading build tools manually..."
    mkdir -p "${EXTRACT_DIR}"

    # Refresh the apt package index without root by using a custom lists dir.
    # Without this, apt-get download tries to fetch stale package versions
    # that have been removed from the mirrors (404 Not Found).
    local apt_lists="${EXTRACT_DIR}/apt-lists"
    mkdir -p "${apt_lists}/partial"
    echo "Updating package index (no root)..."
    apt-get update \
        -o Dir::State::Lists="${apt_lists}" \
        -o Dir::State::status=/dev/null \
        -o APT::Sandbox::User=root \
        -o Acquire::AllowInsecureRepositories=true \
        -o Acquire::AllowDowngradeToInsecureRepositories=true \
        2>/dev/null || true

    # Resolve the full dependency closure for the packages we need.
    PKGS="gcc-aarch64-linux-gnu g++-aarch64-linux-gnu device-tree-compiler \
          mmdebstrap e2fsprogs parted u-boot-tools git build-essential \
          bc bison flex libssl-dev libelf-dev lz4 zstd qemu-user-static \
          binfmt-support proot libc6-dev fakechroot"

    ALL_PKGS=""
    for pkg in ${PKGS}; do
        ALL_PKGS="${ALL_PKGS} ${pkg}"
        # Recursively collect dependencies (no recommends/suggests/conflicts)
        if command -v apt-cache >/dev/null 2>&1; then
            deps="$(apt-cache -o Dir::State::Lists="${apt_lists}" -o Dir::State::status=/dev/null depends --recurse \
                --no-recommends --no-suggests --no-conflicts \
                --no-breaks --no-replaces --no-enhances \
                "${pkg}" 2>/dev/null | grep -E '^[A-Za-z0-9:+.-]+$' | sort -u || true)"
            ALL_PKGS="${ALL_PKGS} ${deps}"
        fi
    done
    # Deduplicate
    ALL_PKGS="$(echo ${ALL_PKGS} | tr ' ' '\n' | sort -u | tr '\n' ' ')"

    echo "Downloading packages: ${ALL_PKGS}"
    # Download packages one at a time so a single 404 doesn't abort the rest.
    local failed=0
    for pkg in ${ALL_PKGS}; do
        ( cd "${EXTRACT_DIR}" && apt-get download -o Dir::State::Lists="${apt_lists}" "${pkg}" ) 2>/dev/null || failed=$((failed + 1))
    done
    echo "Download failures: ${failed}"

    # Extract every .deb we managed to download
    local count=0
    for deb in "${EXTRACT_DIR}"/*.deb; do
        [ -f "${deb}" ] || continue
        dpkg-deb -x "${deb}" "${EXTRACT_DIR}/" 2>/dev/null || true
        count=$((count + 1))
    done
    echo "Extracted ${count} packages to ${EXTRACT_DIR}"

    export PATH="${EXTRACT_DIR}/usr/bin:${EXTRACT_DIR}/usr/sbin:${PATH}"
    export LD_LIBRARY_PATH="${EXTRACT_DIR}/usr/lib/x86_64-linux-gnu:${EXTRACT_DIR}/usr/lib:${LD_LIBRARY_PATH:-}"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
echo "=== Checking build tools ==="
if tools_available; then
    echo "All required tools are already available."
    exit 0
fi

echo "Some required tools are missing. Attempting to install..."

if try_sudo_install; then
    echo "Installing build dependencies with ${SUDO:-direct}..."
    ${SUDO:-} apt-get update
    ${SUDO:-} apt-get install -y \
        git build-essential bc bison flex libssl-dev libelf-dev lz4 zstd \
        device-tree-compiler mmdebstrap e2fsprogs parted u-boot-tools \
        gcc-aarch64-linux-gnu g++-aarch64-linux-gnu qemu-user-static \
        binfmt-support proot libc6-dev fakechroot
else
    manual_install
fi

echo "=== Verifying build tools ==="
if ! tools_available; then
    echo "ERROR: Required tools are still missing after install attempt."
    echo "Required: ${REQUIRED_CMDS}"
    exit 1
fi

echo "All required tools are available:"
for cmd in ${REQUIRED_CMDS}; do
    echo "  ${cmd}: $(command -v "${cmd}" 2>/dev/null || echo "/usr/sbin/${cmd}")"
done
