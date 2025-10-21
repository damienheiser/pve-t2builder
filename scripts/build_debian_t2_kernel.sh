#!/usr/bin/env bash
# Build a vanilla Debian kernel with t2linux patches (usable on PVE too)
# Outputs: out/debian-kernel/*.deb
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/debian-kernel"
WORK="$ROOT/.work/deb-kernel"
T2PATCH_WORK="$ROOT/.work/t2linux"
mkdir -p "$OUT" "$WORK" "$T2PATCH_WORK"

: "${DEBIAN_KERNEL_GIT:=https://salsa.debian.org/kernel-team/linux.git}"
: "${DEBIAN_BRANCH:=bookworm-security}"
: "${T2_PATCH_REPO:=https://github.com/t2linux/linux-t2-patches.git}"
: "${JOBS:=$(nproc)}"
export DEB_BUILD_OPTIONS="parallel=${JOBS}"

need_pkgs=(git devscripts equivs fakeroot quilt bc bison flex libssl-dev libelf-dev dwarves build-essential python3 jq xz-utils zstd dpkg-dev)
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo apt-get install -y "${need_pkgs[@]}"
fi

if [[ ! -d "$WORK/linux" ]]; then
  git clone --depth 1 -b "${DEBIAN_BRANCH}" "${DEBIAN_KERNEL_GIT}" "$WORK/linux"
else
  (cd "$WORK/linux" && git fetch --all --prune && git checkout -f "${DEBIAN_BRANCH}" && git reset --hard "origin/${DEBIAN_BRANCH}")
fi

BASE_KV="$(cd "$WORK/linux" && make kernelversion)"
echo "[*] Debian kernel base ${BASE_KV}"

if [[ ! -d "$T2PATCH_WORK/linux-t2-patches" ]]; then
  git clone --depth 1 "${T2_PATCH_REPO}" "$T2PATCH_WORK/linux-t2-patches"
else
  (cd "$T2PATCH_WORK/linux-t2-patches" && git fetch --all --prune && git reset --hard origin/HEAD)
fi

CANDIDATES=()
mapfile -t CANDIDATES < <(find "$T2PATCH_WORK/linux-t2-patches" -maxdepth 2 -type d -name "linux-${BASE_KV}*" | sort -V)
if [[ ${#CANDIDATES[@]} -eq 0 ]]; then
  if [[ -d "$T2PATCH_WORK/linux-t2-patches/main" ]]; then
    CANDIDATES+=("$T2PATCH_WORK/linux-t2-patches/main")
  fi
fi

if [[ ${#CANDIDATES[@]} -gt 0 ]]; then
  SELECTED="${CANDIDATES[-1]}"
  echo "[*] Applying t2linux patches from ${SELECTED}"
  pushd "$WORK/linux" >/dev/null
  if compgen -G "${SELECTED}/*.patch" > /dev/null; then
    for p in "${SELECTED}"/*.patch; do
      echo "    - $(basename "$p")"
      if ! patch -p1 --force < "$p"; then
        if patch -R -p1 --dry-run < "$p"; then
          echo "      already applied"
        else
          echo "      skipped (conflict)"
        fi
      fi
    done
  fi
  popd >/dev/null
else
  echo "[!] No matching t2linux patch dir; continuing unpatched (DKMS fallback recommended)."
fi

pushd "$WORK/linux" >/dev/null
yes "" | debian/rules debian/control
fakeroot debian/rules clean
fakeroot debian/rules binary-arch
popd >/dev/null

mkdir -p "$OUT"
find "$WORK" -maxdepth 2 -type f -name "*.deb" -print0 | xargs -0 -I{} cp -v "{}" "$OUT"/
echo "[+] Debian kernel .debs at $OUT"
