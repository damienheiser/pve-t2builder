#!/usr/bin/env bash
# Install the built kernel + support package on a running PVE host.
# Usage: ./scripts/install_on_running_pve.sh /path/to/debs
set -euo pipefail
DEBDIR="${1:-.}"
shopt -s nullglob
DEBS=( "$DEBDIR"/*.deb )
if [[ ${#DEBS[@]} -eq 0 ]]; then
  echo "No .deb files found in $DEBDIR"; exit 1
fi

echo "[*] Installing .debs:"
printf '  - %s\n' "${DEBS[@]}"
apt-get update
dpkg -i "${DEBS[@]}" || apt-get -f install -y
update-initramfs -u
update-grub
echo "[+] Installation complete. Reboot to use new kernel."
