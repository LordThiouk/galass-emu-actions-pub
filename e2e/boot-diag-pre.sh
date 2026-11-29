#!/usr/bin/env bash
# Pre-emulator patch for boot_only / lot / camera-diag.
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
if [ -n "$CFG" ] && [ -f "$CFG" ]; then
  sed -i '/^hw\.camera\.back=/d' "$CFG"
  sed -i '/^hw\.camera\.front=/d' "$CFG"
  sed -i '/^hw\.gpu\.mode=/d' "$CFG"
  sed -i '/^hw\.gpu\.enabled=/d' "$CFG"
  # Diag #3 (Papa 19:58): camera virtualscene + GPU swangle_indirect (pas angle_indirect).
  echo 'hw.camera.back=virtualscene' >> "$CFG"
  echo 'hw.camera.front=emulated' >> "$CFG"
  echo 'hw.gpu.enabled=yes' >> "$CFG"
  echo 'hw.gpu.mode=swangle_indirect' >> "$CFG"
  echo "pre-emu PATCHED: $(grep -E 'hw\.camera|hw\.gpu' "$CFG" | tr '\n' ' ')"
else
  echo "pre-emu NO CFG yet — cannot patch camera/gpu"
fi

# Papa 10:39 : capturer stdout/stderr ému dès le lancement (preuve essai 7).
# Soft : ne doit jamais faire échouer le pre-emu. Remplace le binaire SDK in-place
# (PATH enfant ≠ parent android-emulator-runner).
set +e
OUT_DIR="${OUT:-e2e-out}"
mkdir -p "$OUT_DIR/emu" 2>/dev/null || true
REAL_EMU="$(command -v emulator || true)"
if [ -n "$REAL_EMU" ] && [ -x "$REAL_EMU" ]; then
  EMU_DIR="$(dirname "$REAL_EMU")"
  if [ ! -e "$EMU_DIR/emulator.real" ]; then
    mv "$REAL_EMU" "$EMU_DIR/emulator.real"
  fi
  cat > "$EMU_DIR/emulator" <<EOF
#!/usr/bin/env bash
exec "$EMU_DIR/emulator.real" "\$@" > >(tee -a "$OUT_DIR/emu/stdout.log") 2> >(tee -a "$OUT_DIR/emu/stderr.log" >&2)
EOF
  chmod +x "$EMU_DIR/emulator"
  echo "pre-emu WRAP: $EMU_DIR/emulator → tee $OUT_DIR/emu/{stdout,stderr}.log"
else
  echo "pre-emu WRAP skip: emulator binary not on PATH yet"
fi
set -e
exit 0
