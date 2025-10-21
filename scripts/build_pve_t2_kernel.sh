#!/usr/bin/env bash
# Build a Proxmox VE kernel with Apple T2 patches
# Outputs: out/pve-kernel/<version>/*.deb
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/pve-kernel"
WORK="$ROOT/.work/pve-kernel"
T2PATCH_WORK="$ROOT/.work/t2linux"
mkdir -p "$OUT" "$WORK" "$T2PATCH_WORK"

# Defaults (override via env)
: "${PVE_KERNEL_GIT:=https://git.proxmox.com/git/pve-kernel.git}"
: "${PVE_BRANCH:=pve-kernel-6.8}"   # try common branch; script will auto-discover if unset
: "${T2_PATCH_REPO:=https://github.com/t2linux/linux-t2-patches.git}"
: "${JOBS:=$(nproc)}"
: "${USE_CCACHE:=1}"
: "${DEB_BUILD_OPTIONS:=parallel=${JOBS}}"
export DEB_BUILD_OPTIONS

# Dependencies (Debian/Ubuntu names)
need_pkgs=(git devscripts equivs fakeroot quilt bc bison flex libssl-dev libelf-dev dwarves build-essential python3 jq xz-utils zstd dpkg-dev)

echo "[*] Ensuring build deps..."
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo apt-get install -y "${need_pkgs[@]}"
fi

if [[ "${USE_CCACHE}" == "1" ]] && command -v ccache >/dev/null 2>&1; then
  export PATH="/usr/lib/ccache:$PATH"
fi

echo "[*] Cloning/updating pve-kernel..."
if [[ ! -d "$WORK/pve-kernel" ]]; then
  git -c advice.detachedHead=false clone --depth 1 -b "${PVE_BRANCH}" "${PVE_KERNEL_GIT}" "$WORK/pve-kernel" || {
    echo "[!] Branch ${PVE_BRANCH} not found, attempting auto-discovery..."
    git clone --depth 1 "${PVE_KERNEL_GIT}" "$WORK/pve-kernel"
  }
else
  (cd "$WORK/pve-kernel" && git fetch --all --tags --prune)
fi

# If branch didn't exist, pick the latest pve-kernel-* branch
if ! (cd "$WORK/pve-kernel" && git rev-parse --verify "${PVE_BRANCH}" >/dev/null 2>&1); then
  PVE_BRANCH="$(cd "$WORK/pve-kernel" && git branch -r | sed -n 's|  origin/||p' | grep -E '^pve-kernel-' | sort -V | tail -n1)"
  echo "[*] Auto-selected PVE kernel branch: ${PVE_BRANCH}"
  (cd "$WORK/pve-kernel" && git checkout -f "${PVE_BRANCH}")
else
  (cd "$WORK/pve-kernel" && git checkout -f "${PVE_BRANCH}")
fi

# Determine base upstream kernel version from debian/changelog or Makefile
PVE_VER="$(cd "$WORK/pve-kernel" && dpkg-parsechangelog -S Version || echo unknown)"
BASE_KV="$(cd "$WORK/pve-kernel" && grep -Eo '^KERNEL_VER\s*:?=\s*[0-9]+\.[0-9]+(\.[0-9]+)?' Makefile | awk -F'=' '{gsub(/[[:space:]]*/,"",$2);print $2}' || true)"
echo "[*] PVE kernel version: ${PVE_VER} (base ${BASE_KV})"

echo "[*] Fetching t2linux patchset..."
if [[ ! -d "$T2PATCH_WORK/linux-t2-patches" ]]; then
  git clone --depth 1 "${T2_PATCH_REPO}" "$T2PATCH_WORK/linux-t2-patches"
else
  (cd "$T2PATCH_WORK/linux-t2-patches" && git fetch --all --prune && git reset --hard origin/HEAD)
fi

# Best-match directory picker for patch series
PATCH_DIR="$T2PATCH_WORK/linux-t2-patches"
CANDIDATES=()
if [[ -n "${BASE_KV}" ]]; then
  mapfile -t CANDIDATES < <(find "$PATCH_DIR" -maxdepth 2 -type d -name "linux-${BASE_KV}*" | sort -V)
fi
if [[ ${#CANDIDATES[@]} -eq 0 ]]; then
  # Fallback: use 'main' if present
  if [[ -d "$PATCH_DIR/main" ]]; then
    CANDIDATES+=("$PATCH_DIR/main")
  fi
fi
if [[ ${#CANDIDATES[@]} -eq 0 ]]; then
  echo "[!] Could not locate a matching t2linux patch directory for ${BASE_KV}. Proceeding without series; DKMS fallbacks will be needed."
  APPLY_T2=0
else
  APPLY_T2=1
  SELECTED="${CANDIDATES[-1]}"
  echo "[*] Selected patch directory: ${SELECTED}"
fi

# Apply patches into the 'submodule' kernel tree used by pve-kernel
# pve-kernel expects a subdir 'submodules/ubuntu-xx.yy/linux' (or similar). Find it:
SUBKERNEL_DIR="$(cd "$WORK/pve-kernel" && find . -maxdepth 2 -type d -name 'linux' -path './submodules/*' | head -n1)"
if [[ -z "${SUBKERNEL_DIR}" ]]; then
  echo "[!] Could not find embedded linux source under pve-kernel repo; attempting to init submodules/rules..."
  (cd "$WORK/pve-kernel" && git submodule update --init --recursive || true)
  SUBKERNEL_DIR="$(cd "$WORK/pve-kernel" && find . -maxdepth 2 -type d -name 'linux' -path './submodules/*' | head -n1)"
fi
if [[ -z "${SUBKERNEL_DIR}" ]]; then
  echo "[!] Still could not find linux sources. Building may fail. Continuing."
else
  if [[ "${APPLY_T2}" == "1" ]]; then
    echo "[*] Applying t2linux patches to ${SUBKERNEL_DIR}..."
    pushd "$WORK/pve-kernel/$SUBKERNEL_DIR" >/dev/null
    # reset any previous patching
    git restore . 2>/dev/null || true
    git checkout . 2>/dev/null || true
    git clean -fdx 2>/dev/null || true
    # attempt to apply in-order *.patch
    if compgen -G "${SELECTED}/*.patch" > /dev/null; then
      for p in "${SELECTED}"/*.patch; do
        echo "    - applying $(basename "$p")"
        if ! patch -p1 --force < "$p"; then
          echo "[!] patch failed on ${p}, attempting -R to check if already applied..."
          if patch -R -p1 --dry-run < "$p"; then
            echo "    already applied, continuing"
          else
            echo "    giving up on this patch"
          fi
        fi
      done
    else
      echo "[!] No *.patch files in ${SELECTED}; skipping"
    fi
    popd >/dev/null
  fi
fi

echo "[*] Building pve-kernel packages (this can take a long time)..."
pushd "$WORK/pve-kernel" >/dev/null
# Use provided debian/rules
export KBUILD_BUILD_TIMESTAMP="$(date -u)"
fakeroot make -j"$(nproc)" deb || debuild -us -uc -b
popd >/dev/null

# Collect debs
mkdir -p "$OUT"
find "$WORK" -type f -name "*.deb" -print0 | xargs -0 -I{} cp -v "{}" "$OUT"/

echo "[+] Done. Kernel .debs in: $OUT"
