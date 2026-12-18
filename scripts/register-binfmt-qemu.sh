#!/bin/bash
#
# register-binfmt-qemu.sh
#
# Register qemu-aarch64 binfmt_misc handler so mmdebstrap can execute
# arm64 binaries inside the chroot on a non-arm64 host.
#
set -euo pipefail

if [ -x /usr/bin/qemu-aarch64-static ] && [ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
    # binfmt_misc registration for qemu-aarch64-static.
    # Magic: \x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00
    # Mask:  \xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff
    printf ':qemu-aarch64:M:\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-aarch64-static:' \
        | sudo tee /proc/sys/fs/binfmt_misc/register >/dev/null 2>&1 || true
fi
