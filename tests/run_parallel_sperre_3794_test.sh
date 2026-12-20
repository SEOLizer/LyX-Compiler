#!/usr/bin/env bash
# #3794: ein zweiter run_parallel.sh-Lauf darf die Protokolle eines laufenden
# nicht loeschen. Eigenes TEST_LOGDIR -- build/test-logs bleibt unberuehrt.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
lauf() { TEST_LOGDIR="$TMP/logs" TEST_FILTER=kein-test-heisst-so TEST_RUHE_WARTEN=0 \
         bash "$ROOT/tests/run_parallel.sh" >"$TMP/aus" 2>&1; }

mkdir -p "$TMP/logs"; : > "$TMP/logs/vom-ersten-lauf"
exec 8>"$TMP/logs.lock"; flock -n 8 || { echo "FAIL Sperre nicht setzbar"; exit 1; }
if lauf; then nok "zweiter Lauf laeuft trotz Sperre durch"; else ok "zweiter Lauf wird abgewiesen"; fi
[ -f "$TMP/logs/vom-ersten-lauf" ] && ok "Protokolle des ersten Laufs bleiben" || nok "Protokolle geloescht"
grep -q "TEST_LOGDIR" "$TMP/aus" && ok "Meldung nennt den Ausweg" || nok "Meldung ohne TEST_LOGDIR"
exec 8>&-
if lauf; then ok "ohne Sperre laeuft er"; else nok "ohne Sperre abgewiesen: $(tail -3 "$TMP/aus")"; fi
[ ! -f "$TMP/logs/vom-ersten-lauf" ] && ok "und raeumt dann auf" || nok "nicht aufgeraeumt"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
