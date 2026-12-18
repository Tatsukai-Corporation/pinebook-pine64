#!/bin/bash
#
# register-binfmt-qemu.sh
#
# Register qemu-aarch64 binfmt_misc handler so mmdebstrap can execute
# arm64 binaries inside the chroot on a non-arm64 host.
#
# Registers at two levels:
#   1. Kernel binfmt_misc (/proc/sys/fs/binfmt_misc/register) - makes the
#      kernel able to execute aarch64 ELF binaries via qemu-aarch64-static.
#   2. Debian update-binfmts database (/var/lib/binfmts/) - mmdebstrap calls
#      `update-binfmts --query qemu-aarch64` to verify qemu is available,
#      which checks this database, not the kernel directly.
#
set -euo pipefail

QEMU_BIN="/usr/bin/qemu-aarch64-static"

if [ ! -x "$QEMU_BIN" ]; then
    echo "qemu-aarch64-static not found, skipping binfmt registration"
    exit 0
fi

# ---------------------------------------------------------------------------
# 1. Kernel binfmt_misc registration
# ---------------------------------------------------------------------------
if [ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
    printf ':qemu-aarch64:M:\\x7fELF\\x02\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\xb7\\x00:\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\x00\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xfe\\xff\\xff\\xff:%s:' "$QEMU_BIN" \
        | sudo tee /proc/sys/fs/binfmt_misc/register >/dev/null 2>&1 || true
fi

# ---------------------------------------------------------------------------
# 2. Debian update-binfmts database registration
# ---------------------------------------------------------------------------
if command -v update-binfmts >/dev/null 2>&1; then
    # Create the binfmts entry file if it doesn't exist.
    # Format expected by binfmt-support:
    #   line 1: interpreter path
    #   line 2: magic bytes (\x escapes)
    #   line 3: mask bytes (\x escapes)
    if [ ! -f /usr/share/binfmts/qemu-aarch64 ]; then
        sudo mkdir -p /usr/share/binfmts
        sudo tee /usr/share/binfmts/qemu-aarch64 >/dev/null <<'BINFMTS_EOF'
/usr/bin/qemu-aarch64-static
\\x7fELF\\x02\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\xb7\\x00
\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\x00\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xfe\\xff\\xff\\xff
BINFMTS_EOF
    fi
    # Register with update-binfmts so mmdebstrap's check passes.
    sudo update-binfmts --package qemu-aarch64 --install 2>/dev/null || \
        sudo update-binfmts --enable qemu-aarch64 2>/dev/null || true
fi
