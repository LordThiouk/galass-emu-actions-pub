#!/usr/bin/env bash
# Pre-emulator patch for boot_only diag.
# Must be a single-file script: android-emulator-runner runs each YAML line as a separate sh -c.
set -euo pipefail

CFG=""
for cand in \
  "${ANDROID_AVD_HOME:-}/test.avd/config.ini" \
  "$HOME/.android/avd/test.avd/config.ini" \
  "${ANDROID_AVD_HOME:-}/avd/test.avd/config.ini"; do
  if [ -n "${cand}" ] && [ -f "$cand" ]; then CFG="$cand"; break; fi
done
if [ -z "$CFG" ]; then
  CFG=$(find "$HOME/.android" -path '*/test.avd/config.ini' 2>/dev/null | head -1 || true)
fi

echo "boot_only pre-emu CFG=${CFG:-MISSING} ANDROID_AVD_HOME=${ANDROID_AVD_HOME:-unset}"
if [ -z "$CFG" ] || [ ! -f "$CFG" ]; then
  echo "pre-emu NO CFG yet — cannot patch"
  exit 0
fi

sed -i '/^hw\.camera\.back=/d' "$CFG"
sed -i '/^hw\.camera\.front=/d' "$CFG"
sed -i '/^hw\.gpu\.mode=/d' "$CFG"
sed -i '/^hw\.gpu\.enabled=/d' "$CFG"
# Diag #3 (Papa 19:58): camera virtualscene + GPU swangle_indirect (pas angle_indirect).
echo 'hw.camera.back=virtualscene' >> "$CFG"
echo 'hw.camera.front=emulated' >> "$CFG"
echo 'hw.gpu.enabled=yes' >> "$CFG"
echo "hw.gpu.mode=${E2E_GPU:-swangle_indirect}" >> "$CFG"
echo "pre-emu PATCHED: $(grep -E 'hw\.camera|hw\.gpu' "$CFG" | tr '\n' ' ')"
