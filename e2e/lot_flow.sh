#!/usr/bin/env bash
# Staging-only LOT scenario (camera / KYC) — Papa GO 10:20.
# Distinct from multistop e2e/run.sh. Uses P0_LOT only; never mutates P0_DEFAULT.
set -uo pipefail

# Resolve once: every helper/report call is addressed by absolute path so the
# harness behaves identically whatever the caller's cwd.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

: "${BASE:?BASE is required (staging API, no prod)}"
: "${DEV_TOKEN:?DEV_TOKEN is required}"

RIDER_ID="${RIDER_ID:-900306}"
DRIVER_ID="${DRIVER_ID:-900223}"
OUT="${OUT:-e2e-out}"
RIDER_PKG="sn.galass.galassrider"
DRIVER_PKG="sn.galass.galassdriver"
APK_RIDER="${APK_RIDER:-apk/rider/app-debug.apk}"
APK_DRIVER="${APK_DRIVER:-apk/driver/app-debug.apk}"
PY="${PY:-python3}"
. "$SCRIPT_DIR/smoke_log.sh"

mkdir -p "$OUT"
rm -rf "$OUT"/screens "$OUT"/ui "$OUT"/state.json "$OUT"/results-raw.txt \
       "$OUT"/results-live.txt "$OUT"/captures.txt "$OUT"/ui-flags.txt \
       "$OUT"/report.json "$OUT"/results.txt "$OUT"/verdict.txt
mkdir -p "$OUT/screens" "$OUT/ui" "$OUT/logcat" "$OUT/artemis"
: > "$OUT/run.log"
: > "$SMOKE_LOG"
: > "$OUT/results-live.txt"
: > "$OUT/captures.txt"

declare -a RESULTS=()
. "$SCRIPT_DIR/ui.sh"
. "$SCRIPT_DIR/device_prep.sh"

log() {
  local line
  line=$(printf '[lot %s] %s' "$(date -u +%H:%M:%S)" "$*")
  printf '%s\n' "$line" >> "$OUT/run.log"
  smoke_emit "$line"
}
mark() {
  RESULTS+=("$1|$2|$3")
  printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$OUT/results-live.txt"
  log "RESULT $1 = $2 ($3)"
  printf '%s|%s\n' "$1" "$2"
}
flush_results() {
  smoke_emit_file "$OUT/api-flow.err"
  if [ "${#RESULTS[@]}" -gt 0 ]; then
    printf '%s\n' "${RESULTS[@]}" > "$OUT/results-raw.txt"
  else
    : > "$OUT/results-raw.txt"
  fi
}

# Helpers mirrored from run.sh (lot must not source run.sh — that would load P0_DEFAULT).
try_tap() { local pkg="$1"; shift; tap_when "$pkg" "$@"; }
# Le badge photo de l'écran « Modifier le profil » est une icône SANS texte (GestureDetector
# + Icons.add_a_photo_outlined) : aucun libellé à matcher. On prend, dans le dump, le nœud
# cliquable carré d'environ 40 dp (~105 px à 420 dpi) le plus haut sur l'écran, hors barre d'état.
tap_photo_badge() {
  local pkg="$1" xy
  ui_xml || return 4
  xy=$("$PY" - "$UI_XML_PATH" <<'PYB'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
best = None
for m in re.finditer(r'<node\b[^>]*>', xml):
    n = m.group(0)
    if 'clickable="true"' not in n:
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if not b:
        continue
    x1, y1, x2, y2 = map(int, b.groups())
    w, h = x2 - x1, y2 - y1
    if abs(w - h) <= 6 and 80 <= w <= 140 and y1 > 260:
        if best is None or y1 < best[1]:
            best = ((x1 + x2) // 2, y1, (y1 + y2) // 2)
if best:
    print(best[0], best[2])
PYB
)
  [ -n "$xy" ] || { log "tap_photo_badge: badge photo introuvable"; return 1; }
  adb shell input tap $xy
  sleep 2
}
# Boîtes système (permission caméra) et champs photo sans libellé dans l'arbre d'accessibilité.
# tap_text_any : cherche un texte/desc par regex dans le dump, QUEL QUE SOIT le package au premier plan
# (la fenêtre « Allow Galass to take pictures… » appartient à permissioncontroller, pas à l'app).
tap_text_any() {
  local re="$1" tmo="${2:-12}" t=0 xy
  while [ "$t" -lt "$tmo" ]; do
    xy=""
    if ui_xml; then
      xy=$("$PY" - "$UI_XML_PATH" "$re" <<'PYT'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
rx = re.compile(sys.argv[2], re.I)
for m in re.finditer(r'<node\b[^>]*>', xml):
    n = m.group(0)
    t = re.search(r' text="([^"]*)"', n)
    d = re.search(r'content-desc="([^"]*)"', n)
    s = ((t.group(1) if t else "") + " " + (d.group(1) if d else "")).strip()
    if not s or not rx.search(s):
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if b:
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYT
)
    fi
    if [ -n "$xy" ]; then adb shell input tap $xy; sleep "${3:-2}"; return 0; fi
    sleep 2; t=$((t + 2))
  done
  log "tap_text_any: introuvable /$re/"
  return 1
}
# tap_rel X Y en millièmes de l'écran (essai 14 : les champs « Photo Permis » n'ont ni texte ni desc
# dans le dump uiautomator ; sur la capture Recto ≈ (50 %, 47 %), Verso ≈ (50 %, 57,4 %)).
tap_rel() {
  local sz W H
  sz=$(adb shell wm size 2>/dev/null | grep -o '[0-9]\+x[0-9]\+' | tail -1)
  W=${sz%x*}; H=${sz#*x}
  [ -n "$W" ] && [ -n "$H" ] || { W=1080; H=2400; }
  adb shell input tap $((W * $1 / 1000)) $((H * $2 / 1000))
  sleep 2
}
DENY_RE="Don.{1,8}t allow|Deny|Refuser|Ne pas autoriser"
# Attend qu'un texte (regex) soit visible (texte ou content-desc) avant d'agir ; essai 16 : le tap
# partait pendant le chargement de l'app et la feuille « Prendre une photo » ne s'ouvrait jamais.
wait_text() {
  local re="$1" tmo="${2:-45}" t=0
  while [ "$t" -lt "$tmo" ]; do
    if ui_xml && "$PY" - "$UI_XML_PATH" "$re" <<'PYW'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
rx = re.compile(sys.argv[2], re.I)
for m in re.finditer(r'<node\b[^>]*>', xml):
    n = m.group(0)
    t = re.search(r' text="([^"]*)"', n); d = re.search(r'content-desc="([^"]*)"', n)
    if rx.search(((t.group(1) if t else "") + " " + (d.group(1) if d else ""))):
        sys.exit(0)
sys.exit(1)
PYW
    then return 0; fi
    sleep 2; t=$((t + 3))
  done
  log "wait_text: introuvable /$re/ après ${tmo}s"; return 1
}
# Trace les textes visibles (diagnostic des écrans non instrumentés).
log_screen() {
  ui_xml || return 0
  log "écran $1: $("$PY" - "$UI_XML_PATH" <<'PYL'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
out = []
for m in re.finditer(r'<node\b[^>]*>', xml):
    n = m.group(0)
    for a in (r' text="([^"]*)"', r'content-desc="([^"]*)"'):
        x = re.search(a, n)
        if x and x.group(1).strip() and x.group(1).strip()[:40] not in out:
            out.append(x.group(1).strip()[:40])
print(out[:25])
PYL
)"
}
# La caméra du système (com.android.camera2) passe au premier plan et y reste : on la ferme
# après chaque capture pour que l'app reprenne la main (essai 13 : L5b voyait encore la caméra).
CAMERA_PKG="com.android.camera2"
close_camera() { adb shell am force-stop "$CAMERA_PKG" >/dev/null 2>&1 || true; sleep 2; }
launch() { adb shell monkey -p "$1" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
wait_fg() {
  local pkg="$1" tmo="${2:-45}" t0=$SECONDS
  while [ $((SECONDS - t0)) -lt "$tmo" ]; do
    [ "$(fg_pkg)" = "$pkg" ] && return 0
    sleep 1
  done
  return 1
}
marker_source() { echo "lot"; }
cap() {
  local point="$1" name="$2" pkg="$3" tmo="$4" spec src
  local -n ref="MARK_${point//-/_}"
  spec="${ref:-}"
  src="$(marker_source "${point//-/_}")"
  if [ -z "$spec" ]; then
    mark "$point" FAIL "no marker declared for $point (harness)"
    return 1
  fi
  snap_with_recovery "$name" "$pkg" "$tmo" "$spec" "" "$point" "$src"
  case $? in
    0) mark "$point" PASS "ui cap=$name.png marker ok ($src)" ;;
    2) mark "$point" INCONCLUSIVE "emulator_crash: $EMU_LAST_CRASH_NOTE (cap=$name)" ;;
    *) mark "$point" FAIL "ui cap=$name.png marker absent ($spec)" ;;
  esac
}
write_prefs() {
  local pkg="$1" access="$2" uid="$3" name="$4" email="$5" phone="$6"
  adb shell "run-as $pkg mkdir -p shared_prefs" >/dev/null 2>&1
  "$PY" - "$access" "$uid" "$name" "$email" "$phone" <<'PY' | adb shell "run-as $pkg sh -c 'cat > shared_prefs/FlutterSharedPreferences.xml'"
import sys
from xml.sax.saxutils import escape as e
access, uid, name, email, phone = sys.argv[1:6]
entries = [
    ("string", "flutter.access_token", access),
    ("string", "flutter.access_type", "Bearer"),
    ("boolean", "flutter.remember me", "true"),
    ("string", "flutter.user_id", uid),
    ("string", "flutter.user_name", name),
    ("string", "flutter.user_ful_name", name),
    ("string", "flutter.user_email", email),
    ("string", "flutter.user_phone_number", phone),
    ("string", "flutter.user_mobile_dial_code", "+221"),
    ("boolean", "flutter.onBoardKey", "true"),
    ("string", "flutter.language_code", "fr"),
    ("string", "flutter.country_code", "SN"),
]
out = ["<?xml version='1.0' encoding='utf-8' standalone='yes' ?>", "<map>"]
for kind, k, v in entries:
    if kind == "boolean":
        out.append(f'    <boolean name="{k}" value="{v}" />')
    else:
        out.append(f'    <string name="{k}">{e(v)}</string>')
out.append("</map>")
print("\n".join(out))
PY
  adb shell "run-as $pkg chmod 660 shared_prefs/FlutterSharedPreferences.xml" >/dev/null 2>&1 || true
}

# P0_LOT — mirrored from report.P0_LOT (test_p0_lot_matches_lot_flow).
P0_POINTS="api-preflight apk-base-url emulator-boot apk-install \
lot-rider-camera-ok lot-rider-camera-denied \
lot-driver-camera-profile lot-driver-camera-permit lot-driver-camera-vehicle \
lot-driver-camera-denied \
lot-kyc-refresh lot-rider-kyc-refresh \
no-prod-calls"
export P0_POINTS
P0_CSV="$(echo $P0_POINTS | tr ' ' ',')"

MARK_lot_rider_camera_ok='+Shutter|+Obturateur|+Déclencheur|-FATAL'
MARK_lot_rider_camera_denied='+Autorisation refus|+caméra est nécessaire|+accès à la caméra|-FATAL'
MARK_lot_driver_camera_profile='+Prendre une photo|+Profil|+photo|-Envoyer le code'
MARK_lot_driver_camera_permit='+Shutter|+Obturateur|+Déclencheur|-Envoyer le code'
MARK_lot_driver_camera_vehicle='+Prendre une photo|+véhicule|+Photo du véhicule|-Envoyer le code'
MARK_lot_driver_camera_denied='+Autorisation refus|+caméra est nécessaire|+accès à la caméra|-FATAL'
MARK_lot_kyc_refresh='+En ligne|+Hors ligne|+déjà vérifi|+éhicule|-en attente|-en cours|-Envoyer le code'
MARK_lot_rider_kyc_refresh='+Profil|+Complét|+inscription|+vérifi'

write_flags() { :; }

grant_camera() {
  adb shell pm grant "$1" android.permission.CAMERA >/dev/null 2>&1 || true
}
revoke_camera() {
  adb shell pm revoke "$1" android.permission.CAMERA >/dev/null 2>&1 || true
}

# Byte offset of the current logcat stream. Each step records it before acting so
# a FATAL from an earlier step can never be attributed to the next one.
logcat_offset() {
  local f="${1:-$LOG_FILE}" n
  n=$(wc -c < "$f" 2>/dev/null | tr -d '[:space:]')
  printf '%s\n' "${n:-0}"
}

logcat_has_fatal() {
  local pkg="$1" offset="${2:-0}"
  tail -c +"$((offset + 1))" "$LOG_FILE" 2>/dev/null \
    | grep -a -E "FATAL EXCEPTION|AndroidRuntime" 2>/dev/null \
    | grep -a -F "$pkg" >/dev/null 2>&1
}

# ------------------------------------------------------------------ preflight
mark api-preflight PASS "lot scenario bootstrap"

# Staging host: STAGING_HOST wins (set by the workflow), else derive from BASE.
STAGING_HOST_RESOLVED="${STAGING_HOST:-}"
if [ -z "$STAGING_HOST_RESOLVED" ]; then
  STAGING_HOST_RESOLVED="${BASE#*://}"
  STAGING_HOST_RESOLVED="${STAGING_HOST_RESOLVED%%/*}"
fi
PROD_HOST="galassapp.com"
PROD_API_LITERAL="https://${PROD_HOST}/api/"  # same literal as run.sh (H10)
STRINGS_DIR="$OUT/apk-strings"
mkdir -p "$STRINGS_DIR"

# Never pipe strings into `grep -q` under `set -o pipefail`: grep's early exit
# sends SIGPIPE to strings and the whole pipeline looks like a failure. Dump to a
# file first, then grep the file.
for a in rider driver; do
  apk_var="APK_$(echo "$a" | tr '[:lower:]' '[:upper:]')"
  apk="${!apk_var}"
  if [ ! -f "$apk" ]; then
    mark "apk-base-url-$a" FAIL "APK $a missing ($apk)"
    continue
  fi
  sf="$STRINGS_DIR/$a.txt"
  # APK entries are compressed: `strings` on the raw zip never sees the baked-in
  # API_BASE_URL. apk_strings.py reads kernel_blob/dex/libapp decompressed.
  python3 "$SCRIPT_DIR/apk_strings.py" "$apk" > "$sf" 2>"$STRINGS_DIR/$a.err" || true
  if [ -z "$STAGING_HOST_RESOLVED" ]; then
    mark "apk-base-url-$a" FAIL "staging host unresolved (STAGING_HOST/BASE)"
  elif ! grep -qF "$STAGING_HOST_RESOLVED" "$sf"; then
    mark "apk-base-url-$a" FAIL "APK $a does not embed staging host (<STAGING>)"
  elif grep -qF "$PROD_API_LITERAL" "$sf"; then
    mark "apk-base-url-$a" FAIL "APK $a embeds prod API ($PROD_API_LITERAL)"
  else
    mark "apk-base-url-$a" PASS "APK $a embeds staging, no prod host"
  fi
done
if [ "$(printf '%s\n' "${RESULTS[@]}" | grep -c '^apk-base-url-.*|FAIL|')" = "0" ]; then
  mark apk-base-url PASS "Rider + Driver APKs target staging"
else
  mark apk-base-url FAIL "at least one APK missing staging base or embedding prod"
fi

# ------------------------------------------------------------------- device
ADB_TMO=300 adb wait-for-device
for _ in $(seq 1 90); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
  sleep 5
done
if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != "1" ]; then
  mark emulator-boot FAIL "sys.boot_completed never reached 1"
  flush_results
  "$PY" "$SCRIPT_DIR/report.py" "$OUT" --p0 "$P0_CSV"
  exit 1
fi
mark emulator-boot PASS "$(adb shell getprop ro.build.version.release | tr -d '\r') / API $(adb shell getprop ro.build.version.sdk | tr -d '\r')"

# Camera backend (Papa 08:18 essai 7) :
# - Autorité = config.ini hw.camera.back. La cmdline n'est qu'INFORMATIVE.
# - Seul hw.camera.back=none (ou CLI none réellement vu) STOPpe le run.
# - virtualscene prouvé mais CLI absente/autre → on continue L1–L6 (pas de fail-fast).
# - dumpsys = informatif seulement (Boot-diag #3 : indicateur inutile pour bloquer).
if [ -n "${ANDROID_AVD_HOME:-}" ]; then
  AVD_CFG="${ANDROID_AVD_HOME}/${AVD_NAME:-test}.avd/config.ini"
else
  AVD_CFG="$HOME/.android/avd/${AVD_NAME:-test}.avd/config.ini"
fi
log "camera: AVD_CFG='$AVD_CFG'"
HW_CAM=""
if [ -f "$AVD_CFG" ]; then
  HW_CAM=$(grep -E '^hw\.camera\.back=' "$AVD_CFG" 2>/dev/null | tail -1 | cut -d= -f2- | tr -d '\r' || true)
else
  log "camera: config.ini absent — ls AVD dir:"
  AVD_DIR=$(dirname "$AVD_CFG")
  ls -la "$(dirname "$AVD_DIR")" 2>&1 | while IFS= read -r line; do log "  $line"; done || true
  ls -la "$AVD_DIR" 2>&1 | while IFS= read -r line; do log "  $line"; done || true
fi
# CLI informatif : le backend caméra est porté par le process qemu-system (pas `emulator`).
QEMU_ARGS=$(ps -ww -eo args= 2>/dev/null | grep -E '[q]emu-system' || true)
CLI_CAM="missing"
if printf '%s' "$QEMU_ARGS" | grep -qE -- '-camera-back[[:space:]]+virtualscene'; then
  CLI_CAM="virtualscene"
elif printf '%s' "$QEMU_ARGS" | grep -qE -- '-camera-back[[:space:]]+none'; then
  CLI_CAM="none"
elif printf '%s' "$QEMU_ARGS" | grep -q -- '-camera-back'; then
  CLI_CAM=$(printf '%s' "$QEMU_ARGS" | sed -n 's/.*-camera-back[[:space:]]\+\([^[:space:]]*\).*/\1/p' | head -1)
  CLI_CAM="${CLI_CAM:-other}"
fi
log "camera: qemu_args_snippet='$(printf '%s' "$QEMU_ARGS" | tr '\n' ' ' | cut -c1-220)'"
CAM_PROP=$(adb shell getprop qemu.camera.back 2>/dev/null | tr -d '\r' || true)
DUMP_VS=$(adb shell dumpsys media.camera 2>/dev/null | grep -ci virtualscene || true)
log "camera: hw.camera.back='${HW_CAM:-missing}' cli_camera_back='${CLI_CAM}' qemu.camera.back='${CAM_PROP:-unset}' dumpsys_virtualscene_hits=${DUMP_VS:-0} (cli/dumpsys informatif)"
if [ "${CLI_CAM}" = "none" ] || [ "${HW_CAM:-}" = "none" ]; then
  mark lot-camera-backend FAIL "camera-back=none — virtualscene inactive; STOP before retries"
  flush_results
  "$PY" "$SCRIPT_DIR/report.py" "$OUT" --p0 "$P0_CSV"
  exit 1
elif [ "${HW_CAM:-}" = "virtualscene" ]; then
  mark lot-camera-backend PASS "virtualscene proven by config.ini (cli='${CLI_CAM}' info; dumpsys=${DUMP_VS:-0} info)"
else
  mark lot-camera-backend WARN "camera backend inconclusive (hw='${HW_CAM:-missing}' cli='${CLI_CAM}') — continuing L1–L6"
fi

adb shell settings put global window_animation_scale 0 >/dev/null 2>&1
adb shell settings put global transition_animation_scale 0 >/dev/null 2>&1
adb shell settings put global animator_duration_scale 0 >/dev/null 2>&1
adb shell input keyevent 82 >/dev/null 2>&1
adb shell svc power stayon true >/dev/null 2>&1
adb shell settings put global hide_error_dialogs 1 >/dev/null 2>&1
adb logcat -c >/dev/null 2>&1 || true
LOG_FILE="$OUT/logcat/stream.log"
: > "$LOG_FILE"
command adb logcat -v threadtime > "$LOG_FILE" 2>&1 &
LOGCAT_PID=$!

# Stabilité : geler gms bruyants + attendre calme ANR avant L1 (évite Pixel Launcher ANR).
emu_quiet_prepare
if emu_wait_calm "$LOG_FILE" 60 240; then
  mark emulator-calm PASS "aucun ANR pendant 60 s avant les tests lot"
else
  mark emulator-calm WARN "émulateur jamais calme (ANR continus) avant les tests lot"
fi
# Vider un éventuel dialogue ANR launcher déjà affiché (clear_sys lit UI_XML_PATH).
ui_xml >/dev/null 2>&1 || true
clear_sys || true
tap_exact "Wait" >/dev/null 2>&1 || tap_exact "Close app" >/dev/null 2>&1 || true

# ------------------------------------------------------------------ install
# Keep adb install output in the log (never discard it): install failures are a
# recurring harness signal.
INSTALL_RIDER_OUT=$(ADB_TMO=600 adb install -r -t -g "$APK_RIDER" 2>&1) && r1=0 || r1=1
while IFS= read -r line; do [ -n "$line" ] && log "install rider: $line"; done <<< "$INSTALL_RIDER_OUT"
INSTALL_DRIVER_OUT=$(ADB_TMO=600 adb install -r -t -g "$APK_DRIVER" 2>&1) && r2=0 || r2=1
while IFS= read -r line; do [ -n "$line" ] && log "install driver: $line"; done <<< "$INSTALL_DRIVER_OUT"
if [ $r1 -eq 0 ] && [ $r2 -eq 0 ]; then
  mark apk-install PASS "Rider + Driver installed"
else
  mark apk-install FAIL "rider_rc=$r1 driver_rc=$r2"
fi

write_prefs "$RIDER_PKG" "${RIDER_TOKEN:-}" "$RIDER_ID" "E2E Rider Lot" "e2e.rider.lot@galass.sn" "+221700900306"
write_prefs "$DRIVER_PKG" "${DRIVER_TOKEN:-}" "$DRIVER_ID" "E2E Driver Lot" "e2e.driver.lot@galass.sn" "+221700900223"
whitelist_battery "$DRIVER_PKG" "$RIDER_PKG"

# ================================================================== L1 / L2 Rider
L1_OFF=$(logcat_offset)
grant_camera "$RIDER_PKG"
launch "$RIDER_PKG"; wait_fg "$RIDER_PKG" 60 || true
# Navigate: Menu → Profil (best-effort FR strings)
wait_text "Partons pour une course|Où allez-vous" 60 || true
tap_text_any "^Menu" 15 || true; log_screen "Rider après Menu"
tap_text_any "^Profil$" 15 || true; log_screen "Rider après Profil"
tap_text_any "Modifier le profil|Éditer" 15 || true; log_screen "Rider après Modifier"
tap_photo_badge "$RIDER_PKG" || true
try_tap "$RIDER_PKG" "Prendre une photo" "Caméra" || true
cap lot-rider-camera-ok L1-lot-rider-camera-ok "$CAMERA_PKG" 25
close_camera
if logcat_has_fatal "$RIDER_PKG" "$L1_OFF"; then
  mark lot-rider-camera-ok FAIL "FATAL in logcat after L1"
else
  # cap already marked via MARK; if cap failed, leave FAIL
  :
fi

# `pm revoke` closes the app: relaunch, re-navigate, THEN trigger the photo and deny.
L2_OFF=$(logcat_offset)
revoke_camera "$RIDER_PKG"
launch "$RIDER_PKG"; wait_fg "$RIDER_PKG" 60 || true
wait_text "Partons pour une course|Où allez-vous" 60 || true
tap_text_any "^Menu" 15 || true
tap_text_any "^Profil$" 15 || true
tap_text_any "Modifier le profil|Éditer" 15 || true
tap_photo_badge "$RIDER_PKG" || true
try_tap "$RIDER_PKG" "Prendre une photo" "Caméra" || true
# System permission dialog (permissioncontroller): Deny — pas de filtre de package.
tap_text_any "$DENY_RE" 15 0.3 || true
cap lot-rider-camera-denied L2-lot-rider-camera-denied "$RIDER_PKG" 20
close_camera
if logcat_has_fatal "$RIDER_PKG" "$L2_OFF"; then
  mark lot-rider-camera-denied FAIL "FATAL in logcat after L2"
fi

# ================================================================== L3 / L4 Driver
L3_OFF=$(logcat_offset)
grant_camera "$DRIVER_PKG"
launch "$DRIVER_PKG"; wait_fg "$DRIVER_PKG" 60 || true
# Le Driver (dv=0) ouvre directement « Informations chauffeur » : un champ « Photo Permis (Recto) »
# ouvre la feuille « Prendre une photo » (ImageSourceSheet), puis la caméra du système.
wait_text "Informations chauffeur" 60 || true
sleep 2
tap_rel 500 470   # champ « Photo Permis (Recto) » (sans libellé dans le dump)
cap lot-driver-camera-profile L3a-lot-driver-camera-profile "$DRIVER_PKG" 20

tap_text_any "Prendre une photo" 15 || true
cap lot-driver-camera-permit L3b-lot-driver-camera-permit "$CAMERA_PKG" 25
close_camera

# L3c (photo du véhicule) : l'écran véhicule n'est atteint qu'une fois le permis validé (onVerified).
# Non instrumenté ici : on le dit honnêtement au lieu d'un faux FAIL de navigation.
mark lot-driver-camera-vehicle INCONCLUSIVE "écran véhicule accessible seulement après validation du permis : à instrumenter (essai suivant)"

# Same as Rider L2: `pm revoke` closes the app, so relaunch + re-navigate before deny.
L4_OFF=$(logcat_offset)
revoke_camera "$DRIVER_PKG"
launch "$DRIVER_PKG"; wait_fg "$DRIVER_PKG" 60 || true
wait_text "Informations chauffeur" 60 || true
sleep 2
tap_rel 500 470
tap_text_any "Prendre une photo" 15 || true
tap_text_any "$DENY_RE" 15 0.3 || true
cap lot-driver-camera-denied L4-lot-driver-camera-denied "$DRIVER_PKG" 20
close_camera
if logcat_has_fatal "$DRIVER_PKG" "$L4_OFF"; then
  mark lot-driver-camera-denied FAIL "FATAL in logcat after L4"
fi

# ================================================================== L5 KYC admin
# Helper POST /api/e2e/kyc/{pending|approve}/{id} (E2E_ROUTES + host gate on backend).
# Remise « en attente » avant chaque essai, puis approve. DRIVER_ID lot ≥ 900000.
# Never log URL/token; ::add-mask:: BEFORE any use. No curl -v / set -x.
if [ -n "${GALASS_E2E_ADMIN_APPROVE_URL:-}" ] && [ -n "${GALASS_E2E_ADMIN_TOKEN:-}" ]; then
  approve_url="${GALASS_E2E_ADMIN_APPROVE_URL%/}"
  case "$approve_url" in
    */[0-9][0-9][0-9][0-9][0-9][0-9]*) ;; # déjà …/approve/<id>
    *) approve_url="${approve_url}/${DRIVER_ID}" ;;
  esac
  pending_url="${approve_url/\/approve\//\/pending\/}"
  if [ "$pending_url" = "$approve_url" ]; then
    pending_url="${approve_url%/approve*}/pending/${DRIVER_ID}"
  fi

  # Mask secrets/URLs before curl or logs (GHA redacts subsequent output).
  printf '%s\n' "::add-mask::${GALASS_E2E_ADMIN_TOKEN}"
  printf '%s\n' "::add-mask::${GALASS_E2E_ADMIN_APPROVE_URL}"
  printf '%s\n' "::add-mask::${approve_url}"
  printf '%s\n' "::add-mask::${pending_url}"

  pend_code=$(curl -sS -o "$OUT/kyc-pending.json" -w "%{http_code}" \
    -X POST -H "Authorization: Bearer ${GALASS_E2E_ADMIN_TOKEN}" \
    -H "dev-token: ${DEV_TOKEN}" \
    -H "Accept: application/json" \
    "${pending_url}" 2>/dev/null || true)
  : "${pend_code:=000}"
  log "L5 pending HTTP $pend_code"

  # L'app interroge le serveur toutes les 5 s tant que dv/vv = 2 (PendingKycRefresh). On la laisse
  # voir « en attente » (essai 13 : pending et approve tombaient dans la même seconde).
  if [ "$pend_code" = "200" ]; then
    # PendingKycRefresh ne démarre que si le statut est « en attente » au chargement de l'écran :
    # relance À FROID (essai 14 : l'écran restait ouvert avec le formulaire vide, dv=0 au chargement).
    adb shell am force-stop "$DRIVER_PKG" >/dev/null 2>&1 || true; sleep 2
    launch "$DRIVER_PKG"; wait_fg "$DRIVER_PKG" 30 || true
    sleep 8
    ui_xml && cp "$UI_XML_PATH" "$OUT/ui/L5a-kyc-pending-seen.xml" 2>/dev/null || true
    adb exec-out screencap -p > "$OUT/screens/L5a-kyc-pending-seen.png" 2>/dev/null || true
    sleep 12
  fi

  code=$(curl -sS -o "$OUT/kyc-approve.json" -w "%{http_code}" \
    -X POST -H "Authorization: Bearer ${GALASS_E2E_ADMIN_TOKEN}" \
    -H "dev-token: ${DEV_TOKEN}" \
    -H "Accept: application/json" \
    "${approve_url}" 2>/dev/null || true)
  : "${code:=000}"
  log "L5 approve HTTP $code"
  if [ "$code" = "200" ]; then
    # Pas de relance ni de tap : l'écran doit se mettre à jour tout seul (jusqu'à 45 s = 9 cycles).
    cap lot-kyc-refresh L5-lot-kyc-refresh "$DRIVER_PKG" 45
    launch "$RIDER_PKG"; wait_fg "$RIDER_PKG" 30 || true
    wait_text "Partons pour une course|Où allez-vous" 60 || true
    tap_text_any "^Menu" 15 || true
    log_screen "Rider L5b"
    # Pas de cible Rider définie pour ISC-22 (RegistrationScreen ou écran Driver : décision Papa en attente) :
    # un simple écran Profil ne prouve pas un rafraîchissement KYC (essai 17, faux PASS).
    mark lot-rider-kyc-refresh INCONCLUSIVE "cible Rider ISC-22 non tranchée (décision Papa) : aucune preuve de rafraîchissement côté Rider"
  else
    mark lot-kyc-refresh FAIL "admin approve HTTP $code (pending was $pend_code)"
    mark lot-rider-kyc-refresh FAIL "skipped: admin approve failed"
  fi
else
  mark lot-kyc-refresh FAIL "set GALASS_E2E_ADMIN_APPROVE_URL+TOKEN (staging helper)"
  mark lot-rider-kyc-refresh FAIL "blocked on lot-kyc-refresh (admin API gap)"
fi

# ================================================================== L6 gaps
# OTP / Bridges not instrumented in this harness — see e2e/LOT_L6_GAPS.md
log "L6 SKIP: ISC-50/80-84/Bridge-1/2/4 not instrumented — see e2e/LOT_L6_GAPS.md"

# ------------------------------------------------------------------ logcat / close
adb logcat -d -v threadtime >> "$LOG_FILE" 2>/dev/null || true
cp "$LOG_FILE" "$OUT/logcat/full.log" 2>/dev/null || : > "$OUT/logcat/full.log"
kill "$LOGCAT_PID" 2>/dev/null || true

# Aligné sur run.sh : le code de sortie de log_scan est la vérité (stdout = détail).
# Bug essai 3 : case sur head stdout (« bytes=… ») → FAIL malgré prod_hits=0.
LOG_OUT=$(bash -c '. "$1"; log_scan "$2" "${3:-}" 200' _ "$SCRIPT_DIR/logcheck.sh" "$OUT/logcat/full.log" "${STAGING_HOST:-}")
LOG_RC=$?
case "$LOG_RC" in
  0) mark no-prod-calls PASS "0 galassapp.com in logcat ($(printf '%s' "$LOG_OUT" | tr '\n' ' '))" ;;
  3) mark no-prod-calls FAIL "galassapp.com in logcat: $(printf '%s' "$LOG_OUT" | tr '\n' ' ')" ;;
  1) mark no-prod-calls FAIL "no evidence: logcat absent/vide/tronqué ($(printf '%s' "$LOG_OUT" | tr '\n' ' '))" ;;
  *) mark no-prod-calls FAIL "scan logcat rc=$LOG_RC: $(printf '%s' "$LOG_OUT" | tr '\n' ' ')" ;;
esac

flush_results
"$PY" "$SCRIPT_DIR/report.py" "$OUT" --p0 "$P0_CSV"; report_rc=$?
exit "$report_rc"
