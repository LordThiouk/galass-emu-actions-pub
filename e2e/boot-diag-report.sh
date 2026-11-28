#!/usr/bin/env bash
# Post-boot evidence for boot_only diag. Single-file (emulator-runner line-splits YAML).
set -euo pipefail

mkdir -p boot-diag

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

DUMP=$(adb shell dumpsys media.camera 2>/dev/null || true)
FACING_BACK=$(printf '%s\n' "$DUMP" | grep -ciE 'Facing:[[:space:]]*Back' || true)
FACING_FRONT=$(printf '%s\n' "$DUMP" | grep -ciE 'Facing:[[:space:]]*Front' || true)
HITS=$(printf '%s\n' "$DUMP" | grep -ci virtualscene || true)

{
  echo "mode=boot_only"
  echo "diag_attempt=3"
  echo "approach=swangle_indirect_plus_facing_back"
  echo "requested_gpu_cli=swangle_indirect"
  echo "requested_camera_back=virtualscene"
  echo "patch_config_ini=true"
  date -u +"boot_finished_utc=%Y-%m-%dT%H:%M:%SZ"
  echo "CFG=${CFG:-MISSING}"
  echo "ANDROID_AVD_HOME=${ANDROID_AVD_HOME:-unset}"
  echo "--- config.ini hw.camera/gpu ---"
  if [ -n "$CFG" ] && [ -f "$CFG" ]; then
    grep -E 'hw\.camera|hw\.gpu' "$CFG" || true
  else
    echo "(no config.ini)"
  fi
  echo "--- getprop (camera/gpu) ---"
  adb shell getprop | grep -iE 'camera|qemu.camera|gpu|egl|gltransport|gfxstream' || true
  echo "--- dumpsys media.camera Facing lines ---"
  printf '%s\n' "$DUMP" | grep -E 'Facing:|Number of camera|Device [0-9]+ maps' || true
  echo "--- dumpsys media.camera (head 160) ---"
  printf '%s\n' "$DUMP" | head -160 || echo failed
  HW=missing
  GPU_INI=missing
  if [ -n "$CFG" ] && [ -f "$CFG" ]; then
    HW=$(grep '^hw.camera.back=' "$CFG" 2>/dev/null | cut -d= -f2- || echo missing)
    GPU_INI=$(grep '^hw.gpu.mode=' "$CFG" 2>/dev/null | cut -d= -f2- || echo missing)
  fi
  PROP=$(adb shell getprop qemu.camera.back 2>/dev/null | tr -d '\r' || true)
  echo "RESULT hw.camera.back=${HW:-missing}"
  echo "RESULT hw.gpu.mode=${GPU_INI:-missing}"
  echo "RESULT qemu.camera.back=${PROP:-unset}"
  echo "RESULT dumpsys_virtualscene_hits=${HITS:-0}"
  echo "RESULT dumpsys_Facing_Back=${FACING_BACK:-0}"
  echo "RESULT dumpsys_Facing_Front=${FACING_FRONT:-0}"
} | tee boot-diag/report.txt

echo "boot-diag report written"
cat boot-diag/report.txt
