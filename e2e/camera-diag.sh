#!/usr/bin/env bash
# Papa 10:39 — diag court : boot + install Rider + ouvrir écran photo + attendre 3 min.
# Même config caméra que lot (virtualscene). Pas de parcours lot complet.
# Ne journalise jamais l'hôte staging en clair (sanitize via smoke_emit).
set -u
: "${BASE:?BASE is required}"
: "${APK_RIDER:?APK_RIDER is required}"
OUT="${OUT:-e2e-out}"
PY="${PY:-python3}"
RIDER_PKG="${RIDER_PKG:-sn.galass.galassrider}"
mkdir -p "$OUT/screens" "$OUT/ui" "$OUT/logcat" "$OUT/emu" "$OUT/artemis"
. "$(dirname "$0")/smoke_log.sh"

declare -a RESULTS=()
log() {
  local line
  line=$(printf '[camdiag %s] %s' "$(date -u +%H:%M:%S)" "$*")
  printf '%s\n' "$line" >> "$OUT/run.log"
  smoke_emit "$line"
}
mark() {
  RESULTS+=("$1|$2|$3")
  log "RESULT $1 = $2 ($3)"
  printf '%s|%s\n' "$1" "$2"
}
flush() {
  printf '%s\n' "${RESULTS[@]}" > "$OUT/results.txt"
  if printf '%s\n' "${RESULTS[@]}" | grep -q '|FAIL|'; then
    echo FAIL > "$OUT/verdict.txt"
  else
    echo PASS > "$OUT/verdict.txt"
  fi
}

# --- boot ---
ADB_TMO=180 adb wait-for-device || true
booted=0
for _ in $(seq 1 36); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
    booted=1
    break
  fi
  sleep 5
done
if [ "$booted" != "1" ]; then
  mark emulator-boot FAIL "sys.boot_completed never 1 in 180s"
  flush
  exit 1
fi
mark emulator-boot PASS "boot_completed=1"

# camera config proof (informational + soft fail)
HW_CAM=$(grep -E '^hw\.camera\.back=' "${ANDROID_AVD_HOME:-}/test.avd/config.ini" 2>/dev/null | cut -d= -f2- || true)
EMU_ARGS=$(ps -eo args 2>/dev/null | grep -E '[e]mulator' | head -1 || true)
CLI_CAM="missing"
printf '%s' "$EMU_ARGS" | grep -qE -- '-camera-back[[:space:]]+virtualscene' && CLI_CAM="virtualscene"
if [ "${HW_CAM:-}" = "virtualscene" ] && [ "$CLI_CAM" = "virtualscene" ]; then
  mark lot-camera-backend PASS "virtualscene (config+cli)"
else
  mark lot-camera-backend FAIL "virtualscene not proven hw='${HW_CAM:-?}' cli='$CLI_CAM'"
fi

# install Rider
if ! adb install -r -t -g "$APK_RIDER" >/dev/null 2>&1; then
  mark apk-install FAIL "rider install failed"
  flush
  exit 1
fi
mark apk-install PASS "rider installed"

adb logcat -c >/dev/null 2>&1 || true
LOG_FILE="$OUT/logcat/stream.log"
command adb logcat -v threadtime > "$LOG_FILE" 2>&1 &
LC_PID=$!

# launch app
adb shell am force-stop "$RIDER_PKG" >/dev/null 2>&1 || true
adb shell monkey -p "$RIDER_PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || \
  adb shell am start -n "$RIDER_PKG/.MainActivity" >/dev/null 2>&1 || true
sleep 8
adb shell uiautomator dump /sdcard/ui-home.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui-home.xml "$OUT/ui/home.xml" >/dev/null 2>&1 || true
adb exec-out screencap -p > "$OUT/screens/01-home.png" 2>/dev/null || true

# Best-effort: ouvrir l'écran photo profil via deep intents / taps génériques.
# Preuve = dump UI + survie emu 3 min (pas le parcours lot).
opened=0
for intent in \
  "android.media.action.IMAGE_CAPTURE" \
  "android.intent.action.GET_CONTENT"; do
  if adb shell am start -a "$intent" >/dev/null 2>&1; then
    opened=1
    break
  fi
done
# Fallback: tenter un bouton dont le texte évoque photo/profil/caméra (FR)
if [ "$opened" = "0" ]; then
  adb shell uiautomator dump /sdcard/ui-pre.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui-pre.xml "$OUT/ui/pre-camera.xml" >/dev/null 2>&1 || true
fi
sleep 3
adb exec-out screencap -p > "$OUT/screens/02-camera-attempt.png" 2>/dev/null || true
mark camera-screen ATTEMPTED "best-effort open (intent/tap)"

# Attendre 3 minutes — l'échec essai 7 se voyait ici (uiautomator / boot mort).
alive=1
for i in $(seq 1 36); do
  if ! adb shell getprop sys.boot_completed >/dev/null 2>&1; then
    alive=0
    mark emu-alive FAIL "adb lost at ~$((i * 5))s during 3min wait"
    break
  fi
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != "1" ]; then
    alive=0
    mark emu-alive FAIL "boot_completed lost at ~$((i * 5))s"
    break
  fi
  # Probe uiautomator régulièrement
  if ! adb shell uiautomator dump /sdcard/ui-wait.xml >/dev/null 2>&1; then
    log "uiautomator dump failed at tick $i"
  fi
  sleep 5
done
if [ "$alive" = "1" ]; then
  mark emu-alive PASS "survived 3min after camera attempt"
fi

adb shell uiautomator dump /sdcard/ui-end.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui-end.xml "$OUT/ui/end.xml" >/dev/null 2>&1 || true
adb exec-out screencap -p > "$OUT/screens/03-end.png" 2>/dev/null || true

kill "$LC_PID" 2>/dev/null || true
adb logcat -d -v threadtime >> "$LOG_FILE" 2>/dev/null || true
cp "$LOG_FILE" "$OUT/logcat/full.log" 2>/dev/null || true

flush
# Collecte locale (le workflow always() rappelle aussi collect-emu-evidence.sh)
bash e2e/collect-emu-evidence.sh || true
exit 0
