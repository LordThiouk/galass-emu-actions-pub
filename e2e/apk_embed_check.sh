#!/usr/bin/env bash
# Vérifie qu'un APK embarque l'hôte staging (et pas galassapp.com) via unzip.
# Usage: apk_embed_check.sh <apk> <staging_host>
# exit 0 PASS, 1 FAIL, 2 usage/erreur unzip
set -eu
apk="${1:-}"
host="${2:-}"
[ -n "$apk" ] && [ -n "$host" ] && [ -f "$apk" ] || { echo "usage: $0 <apk> <staging_host>" >&2; exit 2; }
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
if ! unzip -q -o "$apk" -d "$tmpdir" 2>"$tmpdir/unzip.err"; then
  echo "unzip_failed"
  exit 2
fi
# Cibles minimales (Papa unzip prompt)
targets=()
[ -f "$tmpdir/assets/flutter_assets/kernel_blob.bin" ] && targets+=("$tmpdir/assets/flutter_assets/kernel_blob.bin")
while IFS= read -r -d '' so; do targets+=("$so"); done < <(find "$tmpdir/lib" -type f -name 'libapp.so' -print0 2>/dev/null || true)
while IFS= read -r -d '' dex; do targets+=("$dex"); done < <(find "$tmpdir" -maxdepth 2 -type f \( -name 'classes*.dex' -o -name '*.dex' \) -print0 2>/dev/null || true)

if [ "${#targets[@]}" -eq 0 ]; then
  echo "no_scan_targets"
  exit 1
fi
staging_hit=0
prod_hit=0
for t in "${targets[@]}"; do
  grep -a -F -q -- "$host" "$t" 2>/dev/null && staging_hit=1
  grep -a -F -q -- "galassapp.com" "$t" 2>/dev/null && prod_hit=1
done
echo "staging_hit=$staging_hit prod_hit=$prod_hit targets=${#targets[@]}"
if [ "$prod_hit" -eq 1 ]; then
  exit 1
fi
if [ "$staging_hit" -eq 1 ]; then
  exit 0
fi
exit 1
