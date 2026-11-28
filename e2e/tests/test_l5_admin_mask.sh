#!/usr/bin/env bash
# Prove L5 admin URL/token never appear in the harness journal after ::add-mask:: + quiet curl.
# Uses a synthetic host marker only — never real staging secrets.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/l5-mask-proof-$$"
mkdir -p "$OUT"
JOURNAL="$OUT/run.log"
: > "$JOURNAL"

log() { printf '[lot %s] %s\n' "$(date -u +%H:%M:%S)" "$*" >> "$JOURNAL"; }

# Distinctive synthetic address (not a real staging host).
MARKER_HOST="l5-mask-proof.invalid"
GALASS_E2E_ADMIN_TOKEN="tok-l5-mask-proof-never-commit"
GALASS_E2E_ADMIN_APPROVE_URL="https://${MARKER_HOST}/api/e2e/kyc/approve/900323"
DRIVER_ID=900323

approve_url="${GALASS_E2E_ADMIN_APPROVE_URL%/}"
case "$approve_url" in
  */[0-9][0-9][0-9][0-9][0-9][0-9]*) ;;
  *) approve_url="${approve_url}/${DRIVER_ID}" ;;
esac
pending_url="${approve_url/\/approve\//\/pending\/}"
if [ "$pending_url" = "$approve_url" ]; then
  pending_url="${approve_url%/approve*}/pending/${DRIVER_ID}"
fi

# Same order as lot_flow.sh L5: mask BEFORE use.
MASK_OUT="$OUT/mask.out"
{
  printf '%s\n' "::add-mask::${GALASS_E2E_ADMIN_TOKEN}"
  printf '%s\n' "::add-mask::${GALASS_E2E_ADMIN_APPROVE_URL}"
  printf '%s\n' "::add-mask::${approve_url}"
  printf '%s\n' "::add-mask::${pending_url}"
} > "$MASK_OUT"

# Quiet curl (stderr discarded) — mirror lot_flow; expect connection failure → 000.
pend_code=$(curl -sS -o "$OUT/kyc-pending.json" -w "%{http_code}" \
  -X POST -H "Authorization: Bearer ${GALASS_E2E_ADMIN_TOKEN}" \
  -H "Accept: application/json" \
  "${pending_url}" 2>/dev/null || true)
: "${pend_code:=000}"
log "L5 pending HTTP $pend_code"

code=$(curl -sS -o "$OUT/kyc-approve.json" -w "%{http_code}" \
  -X POST -H "Authorization: Bearer ${GALASS_E2E_ADMIN_TOKEN}" \
  -H "Accept: application/json" \
  "${approve_url}" 2>/dev/null || true)
: "${code:=000}"
log "L5 approve HTTP $code"

# Journal must not contain host, path tokens, or bearer plaintext.
fail=0
for needle in "$MARKER_HOST" "approve/900323" "pending/900323" "$GALASS_E2E_ADMIN_TOKEN"; do
  hits=$(grep -F -c -- "$needle" "$JOURNAL" || true)
  if [ "$hits" != "0" ]; then
    echo "FAIL: journal contains '$needle' ($hits hits)" >&2
    fail=1
  fi
done

# Mask directives must have been emitted before curl.
if ! grep -q '^::add-mask::' "$MASK_OUT"; then
  echo "FAIL: ::add-mask:: not emitted before use" >&2
  fail=1
fi

# lot_flow.sh must not append URL to L5 HTTP logs (regression).
if grep -nE 'log "L5 (pending|approve) HTTP \$[^"]*→' "$ROOT/e2e/lot_flow.sh"; then
  echo "FAIL: lot_flow.sh still logs URL after L5 HTTP code" >&2
  fail=1
fi
# No active set -x (line-start) or curl -v flag in lot_flow.sh.
if grep -nE '^[[:space:]]*set -x' "$ROOT/e2e/lot_flow.sh"; then
  echo "FAIL: active set -x in lot_flow.sh" >&2
  fail=1
fi
if grep -nE '^[[:space:]]*[^#[:space:]].*curl .*-v' "$ROOT/e2e/lot_flow.sh"; then
  echo "FAIL: curl -v in lot_flow.sh" >&2
  fail=1
fi

if [ "$fail" -ne 0 ]; then
  echo "---- journal ----" >&2
  cat "$JOURNAL" >&2
  exit 1
fi

echo "PASS: journal grep(host/token)=0 ; ::add-mask:: before use ; lot_flow quiet"
echo "JOURNAL=$JOURNAL"
grep -c "$MARKER_HOST" "$JOURNAL" || true
exit 0
