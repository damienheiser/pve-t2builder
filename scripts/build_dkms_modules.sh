#!/usr/bin/env bash
# Build DKMS fallbacks for Apple T2: apple-bce (keyboard/trackpad) and apple-ib-tb (Touch Bar)
# Outputs: out/dkms/*.deb
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/dkms"
WORK="$ROOT/.work/dkms"
mkdir -p "$OUT" "$WORK"

: "${APPLE_BCE_REPO:=https://github.com/t2linux/apple-bce-drv.git}"
: "${APPLE_IB_TB_REPO:=https://github.com/t2linux/apple-ib-drv.git}"
: "${JOBS:=$(nproc)}"

need_pkgs=(git dkms debhelper-compat dh-dkms build-essential linux-headers-$(uname -r) devscripts equivs fakeroot)
echo "[*] Ensuring build deps..."
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo apt-get install -y "${need_pkgs[@]}" || true
fi

build_one() {
  local name="$1" repo="$2"
  local dir="$WORK/$name"
  if [[ ! -d "$dir" ]]; then
    git clone --depth 1 "$repo" "$dir"
  else
    (cd "$dir" && git fetch --all --prune && git reset --hard origin/HEAD)
  fi
  pushd "$dir" >/dev/null
  # If the repo already has debian packaging, build it; otherwise create a simple dkms package
  if [[ -d debian ]]; then
    echo "[*] Building debian dkms for $name"
    debuild -us -uc -b
  else
    echo "[*] Creating minimal dkms packaging for $name"
    ver="$(git rev-parse --short HEAD)"
    pkg="${name}-dkms_${ver}_all.deb"
    TMP="$dir/.pkg"
    rm -rf "$TMP"; mkdir -p "$TMP/DEBIAN" "$TMP/usr/src/${name}-${ver}"
    rsync -a --exclude .git ./ "$TMP/usr/src/${name}-${ver}/"
    cat > "$TMP/DEBIAN/control" <<EOF
Package: ${name}-dkms
Version: ${ver}
Section: kernel
Priority: optional
Architecture: all
Depends: dkms (>= 2.1.0.0)
Maintainer: pve-t2builder
Description: DKMS module ${name} for Apple T2 hardware
EOF
    cat > "$TMP/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
module="$(basename /usr/src/* | sed 's/-[0-9a-f]\{7\}$//')"
ver="$(basename /usr/src/* | sed 's/.*-\([0-9a-f]\{7\}\)$/\1/')"
dkms add -m "$module" -v "$ver" || true
dkms build -m "$module" -v "$ver" || true
dkms install -m "$module" -v "$ver" --force || true
exit 0
EOF
    chmod 0755 "$TMP/DEBIAN/postinst"
    dpkg-deb --build "$TMP" "$dir/$pkg"
    mv -v "$dir/$pkg" "$OUT/"
    popd >/dev/null
    return
  fi
  popd >/dev/null
  # collect
  find "$WORK" -type f -name "*.deb" -print0 | xargs -0 -I{} bash -c 'f="{}"; [[ "$f" == *dkms*all.deb || "$f" == *-dkms_*all.deb ]] && cp -v "$f" "'"$OUT"'"/'
}

build_one "apple-bce" "$APPLE_BCE_REPO"
build_one "apple-ib-tb" "$APPLE_IB_TB_REPO"

echo "[+] DKMS debs in: $OUT"
