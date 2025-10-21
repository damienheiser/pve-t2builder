#!/usr/bin/env bash
# Remix the official Proxmox VE ISO to inject the T2-patched kernel and firmware.
# Outputs: out/iso/proxmox-ve_*_t2.iso
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/iso"
WORK="$ROOT/.work/iso"
KOUT="$ROOT/out/pve-kernel"
SUPPORT="$ROOT/out/support"
mkdir -p "$OUT" "$WORK" "$SUPPORT"

: "${PVE_ISO_URL:=https://enterprise.proxmox.com/iso/proxmox-ve_8.2-2.iso}"
: "${FIRMWARE_EMBED:=1}"  # set to 0 to skip
: "${APT_MIRROR:=http://deb.debian.org/debian}"
: "${JOBS:=$(nproc)}"

need=(wget xorriso bsdtar xz-utils zstd p7zip-full genisoimage)
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo apt-get install -y "${need[@]}"
fi

ISO="$WORK/pve.iso"
if [[ ! -f "$ISO" ]]; then
  echo "[*] Downloading PVE ISO..."
  wget -O "$ISO" "$PVE_ISO_URL"
fi

echo "[*] Extracting ISO..."
MNT="$WORK/mnt"; rm -rf "$MNT"; mkdir -p "$MNT"
xorriso -osirrox on -indev "$ISO" -extract / "$MNT"

# Inject kernel debs into pool/ and modify installer seed to prefer them
echo "[*] Collecting kernel debs..."
mapfile -t DEBS < <(find "$KOUT" -maxdepth 1 -type f -name "*.deb" | sort)
if [[ ${#DEBS[@]} -eq 0 ]]; then
  echo "[!] No kernel debs in $KOUT; run scripts/build_pve_t2_kernel.sh first."
  exit 1
fi
mkdir -p "$MNT/pool/t2"
for d in "${DEBS[@]}"; do
  cp -v "$d" "$MNT/pool/t2/"
done

# Build and include the support package
SUP_DIR="$ROOT/pve-t2-support"
SUP_DEB="$SUPPORT/$(awk -F': ' '/Package:/ {p=$2} /Version:/ {v=$2} END{print p"_"v"_all.deb"}' "$SUP_DIR/DEBIAN/control")"
if [[ ! -f "$SUP_DEB" ]]; then
  echo "[*] Building support package..."
  OUTSUP="$ROOT/out/support"
  rm -f "$OUTSUP"/*.deb
  dpkg-deb --build "$SUP_DIR" "$OUTSUP/"
  SUP_DEB="$(ls -1 "$OUTSUP"/*.deb | head -n1)"
fi
cp -v "$SUP_DEB" "$MNT/pool/t2/"

# Optionally embed firmware meta to pull during install (net-enabled)
if [[ "$FIRMWARE_EMBED" == "1" ]]; then
  echo "[*] Creating a minimal apt repo list to fetch firmware at install-time..."
  mkdir -p "$MNT/t2repo"
  cat > "$MNT/t2repo/firmware.sources" <<EOF
Types: deb
URIs: ${APT_MIRROR}
Suites: bookworm bookworm-updates bookworm-backports
Components: main non-free-firmware contrib
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
  # Add a tiny preseed to install firmware + support package + kernel meta
  cat > "$MNT/t2repo/preseed.cfg" <<'EOF'
d-i preseed/late_command string \
  in-target apt-get update; \
  in-target apt-get install -y firmware-brcm80211 firmware-misc-nonfree firmware-amd-graphics firmware-realtek firmware-bnx2x; \
  in-target dpkg -i /cdrom/pool/t2/*.deb || true; \
  in-target update-initramfs -u; \
  in-target update-grub;
EOF
fi

# Adjust GRUB defaults on the ISO to set gfxmode
if [[ -f "$MNT/boot/grub/grub.cfg" ]]; then
  echo "[*] Tweaking boot/grub/grub.cfg for readable gfx mode..."
  sed -i 's/set default="0"/set default="0"\nset gfxmode=1920x1200,1680x1050,1280x800,auto\nset gfxpayload=keep/' "$MNT/boot/grub/grub.cfg" || true
fi

OUTISO="$OUT/$(basename "$PVE_ISO_URL" .iso)_t2.iso"
echo "[*] Repacking ISO -> $OUTISO"
xorriso -as mkisofs -r -V "PVE_T2" \
  -o "$OUTISO" \
  -J -l -joliet-long -cache-inodes \
  -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin \
  -partition_offset 16 \
  -c isolinux/boot.cat \
  -b isolinux/isolinux.bin \
     -no-emul-boot -boot-load-size 4 -boot-info-table \
  -eltorito-alt-boot \
  -e boot/grub/efi.img \
     -no-emul-boot \
  "$MNT"

echo "[+] Done. ISO at: $OUTISO"
