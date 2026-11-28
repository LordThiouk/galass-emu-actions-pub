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

{
  echo "mode=boot_only"
  echo "diag_attempt=2"
  echo "approach=C_ini_gpu_and_camera"
  echo "requested_gpu_cli=angle_indirect"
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
  echo "--- dumpsys media.camera (head) ---"
  adb shell dumpsys media.camera 2>/dev/null | head -120 || echo failed
  HITS=$(adb shell dumpsys media.camera 2>/dev/null | grep -ci virtualscene || true)
  HITS=${HITS:-0}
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
  echo "RESULT dumpsys_virtualscene_hits=${HITS}"
} | tee boot-diag/report.txt

echo "boot-diag report written"
cat boot-diag/report.txt
