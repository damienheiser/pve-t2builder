#!/usr/bin/env bash
# Local smoke tests: check file layout, executable bits, and shell syntax.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "[*] Checking required files exist..."
req=(
  README.md LICENSE
  scripts/build_pve_t2_kernel.sh
  scripts/build_dkms_modules.sh
  scripts/build_iso_with_t2.sh
  scripts/install_on_running_pve.sh
  scripts/set_display_scaling.sh
  scripts/build_debian_t2_kernel.sh
  pve-t2-support/DEBIAN/control
  pve-t2-support/DEBIAN/postinst
  tests/test_artifacts.sh
  .github/workflows/release.yml
)
for f in "${req[@]}"; do
  [[ -e "$ROOT/$f" ]] || { echo "[!] missing $f"; exit 1; }
done

echo "[*] Checking executable bits on scripts..."
for s in "$ROOT"/scripts/*.sh "$ROOT"/tests/*.sh; do
  [[ -x "$s" ]] || { echo "[!] not executable: $s"; exit 1; }
done
[[ -x "$ROOT/pve-t2-support/DEBIAN/postinst" ]] || { echo "[!] postinst not executable"; exit 1; }

echo "[*] Syntax check with bash -n..."
for s in "$ROOT"/scripts/*.sh "$ROOT"/tests/*.sh "$ROOT"/pve-t2-support/DEBIAN/postinst; do
  bash -n "$s"
done

echo "[*] YAML presence sanity for workflow..."
grep -q '^name:' "$ROOT/.github/workflows/release.yml"

echo "[+] Smoke tests passed."
