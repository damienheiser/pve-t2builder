#!/usr/bin/env bash
# Create a local apt repository from built artifacts (kernel + support + dkms).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out"
REPO="$OUT/aptrepo"
mkdir -p "$REPO/pool/main" "$REPO/dists/stable/main/binary-amd64"

find "$OUT" -type f -name "*.deb" -print0 | xargs -0 -I{} cp -v "{}" "$REPO/pool/main/"

pushd "$REPO" >/dev/null
apt-ftparchive packages pool/main > dists/stable/main/binary-amd64/Packages
gzip -f -k dists/stable/main/binary-amd64/Packages
apt-ftparchive release dists/stable > dists/stable/Release
popd >/dev/null

echo "[+] Local repo at $REPO (use with: deb [trusted=yes] file:$REPO stable main)"
