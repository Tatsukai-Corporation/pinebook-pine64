#!/usr/bin/env bash
#
# pinebook-wifi-fix.sh
#
# Reload the Realtek RTL8723CS (rtw8723cs) Wi-Fi module after
# firmware-realtek has been installed, and regenerate the initramfs so the
# firmware (rtw88/rtw8703b_fw.bin, rtw8703b_wow_fw.bin) is available from the
# next boot.
#
# This addresses the recurring PineBook issue where rtw8723cs probes before
# /lib/firmware is populated and fails with:
#   Direct firmware load for rtw88/rtw8703b_fw.bin failed with error -2
#   probe with driver rtw8723cs failed with error -22
#
# Run as root on the PineBook.

set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run as root (use sudo)." >&2
    exit 1
fi

export PATH="$PATH:/sbin:/usr/sbin"

FIRMWARE_DIR="/lib/firmware/rtw88"
FW_FILES=("rtw8703b_fw.bin" "rtw8703b_wow_fw.bin")

echo "[1/4] Verifying firmware-realtek is installed..."
if ! dpkg -s firmware-realtek >/dev/null 2>&1; then
    echo "firmware-realtek is not installed. Install it first:" >&2
    echo "  apt update && apt install -y firmware-realtek" >&2
    exit 1
fi

echo "[2/4] Checking firmware files in $FIRMWARE_DIR..."
for fw in "${FW_FILES[@]}"; do
    if [ ! -s "$FIRMWARE_DIR/$fw" ]; then
        echo "Missing or empty $FIRMWARE_DIR/$fw" >&2
        exit 1
    fi
    echo "  $fw present ($(stat -c %s "$FIRMWARE_DIR/$fw") bytes)"
done

echo "[3/4] Reloading rtw8723cs module..."
modprobe -r rtw8723cs rtw88_8723cs rtw88_8703b rtw88_core 2>/dev/null || true
modprobe rtw8723cs

echo "[4/4] Regenerating initramfs so firmware is available at boot..."
update-initramfs -u -k all

echo
echo "Done. Verify the Wi-Fi interface appeared:"
echo "  ip link show"
echo "  dmesg -T | grep -iE 'rtw|8723|wlan'"
echo "  nmcli device wifi list --rescan yes"
