#!/usr/bin/env bash
# Basic validation that expected modules are present in built kernel .debs
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/.test"
OUT="$ROOT/out/pve-kernel"
rm -rf "$WORK"; mkdir -p "$WORK"

fail=0
for deb in "$OUT"/*.deb; do
  echo "[*] Inspecting $(basename "$deb")"
  dpkg-deb -x "$deb" "$WORK/ext"
done

KBASE=$(find "$WORK/ext/lib/modules" -maxdepth 1 -type d -printf "%f\n" | sort -V | tail -n1 || true)
if [[ -z "${KBASE:-}" ]]; then
  echo "[!] No modules extracted"; exit 1
fi

REQ=(apple-bce.ko apple-ib-tb.ko hid-apple.ko brcmfmac.ko btusb.ko amdgpu.ko i915.ko)
for m in "${REQ[@]}"; do
  if ! find "$WORK/ext/lib/modules/$KBASE" -type f -name "$m" | grep -q .; then
    echo "[!] Missing module: $m"
    fail=1
  else
    echo "[+] Found $m"
  fi
done

if [[ $fail -ne 0 ]]; then
  echo "Module presence test FAILED"; exit 1
fi
echo "Module presence test OK"
