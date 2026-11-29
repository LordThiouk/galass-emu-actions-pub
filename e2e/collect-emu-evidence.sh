#!/usr/bin/env bash
# Collecte post-échec (ou always) — ne fait jamais échouer le job (exit 0).
# Adresse staging absente des fichiers : sanitize --rewrite-tree après coup.
set -u
OUT="${OUT:-e2e-out}"
DEST="$OUT/emu-evidence"
mkdir -p "$DEST" "$OUT/logcat" 2>/dev/null || true
note() { printf '%s\n' "$*" >> "$DEST/collect.txt" 2>/dev/null || true; }
note "collect-emu-evidence $(date -u +%Y-%m-%dT%H:%M:%SZ)"

# 1) logcat toutes mémoires (si adb répond)
if command -v adb >/dev/null 2>&1; then
  adb logcat -d -b all -v threadtime > "$DEST/logcat-all.txt" 2>"$DEST/logcat-all.err" || note "logcat -d failed rc=$?"
  cp -f "$DEST/logcat-all.txt" "$OUT/logcat/full-dump.txt" 2>/dev/null || true
  adb shell dumpsys activity processes > "$DEST/dumpsys-activity-processes.txt" 2>"$DEST/dumpsys.err" \
    || note "dumpsys activity processes failed"
else
  note "adb absent"
fi

# 2) crash dumps émulateur
for d in /tmp/android-runner "$HOME/android-runner" /tmp; do
  [ -d "$d" ] || continue
  found=$(find "$d" -maxdepth 3 -name 'emu-crash-*' 2>/dev/null | head -20 || true)
  if [ -n "$found" ]; then
    mkdir -p "$DEST/emu-crash"
    # shellcheck disable=SC2086
    cp -f $found "$DEST/emu-crash/" 2>/dev/null || note "cp emu-crash failed"
    note "emu-crash copied from $d"
  fi
done

# 3) journaux émulateur déjà présents (stdout/stderr si tee/wrapper)
for f in \
  "$OUT/emu/stdout.log" "$OUT/emu/stderr.log" \
  "$HOME/.android/emu-crash-*.log" \
  /tmp/emulator-*.log; do
  for g in $f; do
    [ -f "$g" ] || continue
    cp -f "$g" "$DEST/" 2>/dev/null || true
    note "copied $(basename "$g")"
  done
done

# 4) sanitize tree (staging → <STAGING>) — best effort
if [ -f e2e/sanitize.py ]; then
  STAGING_HOST="${STAGING_HOST:-${BASE#*://}}"
  export STAGING_HOST BASE="${BASE:-}"
  python3 e2e/sanitize.py --rewrite-tree "$DEST" --rewrite-tree "$OUT/logcat" 2>>"$DEST/collect.txt" || true
fi

note "collect done"
exit 0
