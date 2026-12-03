<img src="assets/logo.svg" alt="" width="88" height="88">

# pve-t2builder

Build and package a **Proxmox VE kernel patched for Apple T2** (2018–2020 Intel MacBook Pro/iMac Pro/Mac mini) using the [`t2linux`](https://github.com/t2linux) patchset. This repo also:

- Produces a **one-off Debian kernel** with T2 patches that you can install on a running Proxmox host.
- Optionally **remixes the official PVE ISO** to include the T2-patched kernel + non-free firmware for Wi‑Fi, Bluetooth, GPU, keyboard/trackpad.
- Adds a small **`pve-t2-support`** package that installs modprobe settings, initramfs hooks, and GRUB tweaks for usable console/GUI scaling and input devices.
- **GitHub Actions** workflow to build, test, and publish **Release artifacts** automatically (kernel `.deb`s, ISO, and the support package).

> Target OS baseline: Proxmox VE 8.x (Debian 12 “bookworm”). It will likely continue working for 9.x with minor adjustments.
>
> Hardware focus: Intel T2 Macs (2018–2020) e.g. MacBookPro15,1 / 15,2 / 16,1; iMacPro1,1; Macmini8,1. (Apple Silicon is **not** supported by Proxmox.)

---

## Quick start (local build on Debian/Ubuntu builder)

> Recommended: build inside an **Ubuntu 22.04** or **Debian 12** VM with at least 8 CPUs / 32 GB RAM for acceptable build times.

```bash
sudo apt-get update
sudo apt-get install -y git curl ca-certificates gnupg build-essential \
  devscripts equivs fakeroot quilt bc bison flex libssl-dev libelf-dev \
  dwarves ccache python3 jq xz-utils zstd pxz pigz \
  debhelper-compat dh-kmod dkms \
  wget p7zip-full xorriso isolinux syslinux-utils genisoimage

git clone https://example.com/pve-t2builder.git
cd pve-t2builder

# 1) Build the PVE kernel with T2 patches
./scripts/build_pve_t2_kernel.sh

# 2) (optional) Build DKMS fallbacks (apple-bce/ib-tb) for the kernel you just built
#    This also works for an existing PVE kernel if you skip step 1.
./scripts/build_dkms_modules.sh

# 3) (optional) Remix the official Proxmox ISO to include the new kernel + firmware
./scripts/build_iso_with_t2.sh

# 4) (optional) Install on an already-running PVE
#    Copy *.deb to the host and run:
#    on PVE host ->  scp kernel*.deb pve-t2-support_*.deb root@pve:/root/
#    on PVE host ->  ./scripts/install_on_running_pve.sh /root
```

Artifacts will be written under `out/`:

- `out/pve-kernel/<version>/*.deb` — T2‑patched PVE kernel packages (headers, image, meta)
- `out/dkms/*.deb` — DKMS modules for T2 (BCE + Touch Bar) as fallback
- `out/support/pve-t2-support_*.deb` — helper/UX package (initramfs + scaling + modprobe)
- `out/iso/proxmox-ve_*_t2.iso` — optional rebuilt ISO with the above embedded

---

## What gets enabled

- **Keyboard/trackpad** via `apple-bce` (T2 bridge) and `apple-ib-tb` (Touch Bar)
- **Wi‑Fi** via `brcmfmac` (Broadcom PCIe FullMAC) + firmware from `firmware-brcm80211`
- **Bluetooth** via `btusb` + required firmware blobs
- **Display**: Intel iGPU (`i915`) and/or AMD dGPU (`amdgpu`) with non-free firmware;
  GRUB is set to a sane graphics mode (e.g., 1920×1200) so the console is readable.
- **Quality of life**: `hid_apple` options for function keys; initramfs ensures the devices
  are available at early boot for a local console.

---

## Display scaling (HIDPI)

By default, the support package sets:

- `/etc/default/grub`: `GRUB_GFXMODE=1920x1200x32` and `GRUB_GFXPAYLOAD_LINUX=keep`
- Console font to Terminus 16 for readable TTY
- Add a small `set_display_scaling.sh` you can run post‑install if you use a desktop session on PVE (not typical).

You can tweak `GRUB_GFXMODE` to 1680×1050, 1920×1200, or 2880×1800 as you prefer.

---

## Notes on firmware and licensing

The ISO remix step pulls Debian’s `non-free-firmware` blobs via apt and embeds them. This is permitted for redistribution under Debian’s terms; individual firmware licenses vary. If you prefer to **not** redistribute firmware, set `FIRMWARE_EMBED=0` before running `build_iso_with_t2.sh`.

---

## CI

GitHub Actions workflow `.github/workflows/release.yml` builds on tags and push to `main`:
- Finds the matching PVE kernel branch
- Applies t2linux patches (best-match by base version)
- Builds kernel `.deb`s and DKMS fallbacks
- Packs and uploads an optional ISO remix
- Runs tests under `tests/test_artifacts.sh` to validate that expected modules exist
- Publishes a Release with checksums

---

## Troubleshooting

- If Wi‑Fi doesn’t appear: ensure `firmware-brcm80211` is installed and `bcma` is not binding to the device. The support package already sets a conservative module order.
- If keyboard/trackpad don’t work: verify `apple-bce` loaded (`dmesg | grep apple-bce`), and rebuild DKMS fallbacks.
- AMD dGPU black screen: try boot param `amdgpu.dpm=0` or `amdgpu.sg_display=0` (older Navi). Add via `/etc/default/grub` and `update-grub`.

---

## Credits

- **t2linux** for the patchsets and driver work
- **Proxmox** team for the kernel packaging and PVE itself
- Various kernel devs and Debian maintainers for firmware packages

MIT licensed (see `LICENSE`).
