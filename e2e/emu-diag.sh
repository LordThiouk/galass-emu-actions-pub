#!/usr/bin/env bash
# Diagnostic court (Papa 29/11) : l'émulateur survit-il au Rider sur la carte ?
# UNE seule variable change vs essai 8 : le backend GPU (E2E_GPU). Pas de scénario,
# pas d'API staging, pas de comptes. Sortie : $OUT/diag-emu/ (chiffré avec le reste).
set -uo pipefail
set +x

OUT="${OUT:-e2e-out}"
D="$OUT/diag-emu"
PKG="${RIDER_PKG:-sn.galass.galassrider}"
APK="${APK_RIDER:-apk/rider/app-debug.apk}"
WAIT_S="${DIAG_WAIT_S:-180}"
STEP_S="${DIAG_STEP_S:-15}"
mkdir -p "$D" "$OUT"
S="$D/timeline.txt"
say() { echo "[$(date -u +%T)] $*" | tee -a "$S"; }

collect() {
  {
    echo "date=$(date -u +%FT%TZ)"
    echo "adb_state=$(timeout 10 adb get-state 2>&1 | head -1)"
    echo "--- processus émulateur"
    ps -eo pid,etime,rss,cmd 2>/dev/null | grep -E 'qemu|emulator' | grep -v grep | cut -c1-200
    echo "--- mémoire / charge"; free -m 2>&1; uptime 2>&1
    echo "--- noyau (OOM / segfault)"
    { sudo -n dmesg 2>/dev/null || dmesg 2>/dev/null; } | grep -iE 'oom|out of memory|killed process|segfault|qemu' | tail -50
  } > "$D/host-state.txt" 2>&1
  cp -r /tmp/android-runner/emu-crash-* "$D/" 2>/dev/null || true
  timeout 30 adb logcat -d -b all -v threadtime > "$D/logcat-final.log" 2>&1 || true
}
trap collect EXIT

emu_alive() { pgrep -f 'qemu-system' >/dev/null 2>&1; }

say "gpu=${E2E_GPU:-?} wait=${WAIT_S}s apk=$APK"
timeout 60 adb wait-for-device || say "adb wait-for-device: échec"
adb logcat -c 2>/dev/null || true
( adb logcat -b all -v threadtime > "$D/logcat-stream.log" 2>&1 & )

if ! ADB_TMO=600 timeout 600 adb install -r -t -g "$APK" > "$D/install.txt" 2>&1; then
  say "install rider: ÉCHEC (voir install.txt)"; echo "DIAG INCONCLUSIVE install" > "$OUT/verdict.txt"; exit 0
fi
say "install rider: OK"
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > "$D/launch.txt" 2>&1
say "rider lancé"

died_at=""
t=0
while [ "$t" -lt "$WAIT_S" ]; do
  sleep "$STEP_S"; t=$(( t + STEP_S ))
  if ! emu_alive; then died_at="$t"; say "ÉMULATEUR MORT à t=${t}s"; break; fi
  pid=$(timeout 10 adb shell pidof "$PKG" 2>/dev/null | tr -d '\r')
  say "t=${t}s emu=vivant rider_pid=${pid:-absent}"
done

if [ -z "$died_at" ]; then
  say "survie de ${WAIT_S}s sur la carte — test caméra (virtualscene)"
  timeout 20 adb shell am start -a android.media.action.IMAGE_CAPTURE > "$D/camera.txt" 2>&1 || true
  sleep 30
  if emu_alive; then say "survie après ouverture caméra"; else died_at="cam"; say "ÉMULATEUR MORT après caméra"; fi
fi

if [ -n "$died_at" ]; then
  echo "DIAG EMU_DIED gpu=${E2E_GPU:-?} at=${died_at}" > "$OUT/verdict.txt"
else
  echo "DIAG EMU_SURVIVED gpu=${E2E_GPU:-?}" > "$OUT/verdict.txt"
fi
cat "$OUT/verdict.txt" | tee -a "$S"
exit 0
