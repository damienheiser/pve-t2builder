#!/usr/bin/env bash
# Set sane GRUB graphics mode + console font on PVE for HIDPI laptops.
set -euo pipefail

MODE="${1:-1920x1200x32}"
GRUB=/etc/default/grub
FONT=/etc/default/console-setup

sudo sed -i 's/^GRUB_GFXMODE=.*/GRUB_GFXMODE='"$MODE"'/; s/^#\?GRUB_GFXMODE=.*/GRUB_GFXMODE='"$MODE"'/' "$GRUB" || true
sudo sed -i 's/^#\?GRUB_GFXPAYLOAD_LINUX=.*/GRUB_GFXPAYLOAD_LINUX=keep/' "$GRUB" || true
sudo update-grub || true

sudo sed -i 's/^#\?FONTFACE=.*/FONTFACE="Terminus"/; s/^#\?FONTSIZE=.*/FONTSIZE="16x32"/' "$FONT" || true
sudo dpkg-reconfigure -f noninteractive console-setup || true

echo "[+] Set GRUB_GFXMODE=$MODE and console font to Terminus 16"
