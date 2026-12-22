#!/usr/bin/env bash
# tests/check_binary_rc_3822_test.sh -- #3822: --check-binary mit ungueltigem
# Lizenzschluessel endet nicht mehr mit 0. Beide Seiten: ohne jede Lizenz
# bleibt der Dev-Lauf bei 0 (nur ein ungueltiger Schluessel ist ein Fehler).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
ECHT="$LYXC"   # --check-binary liest das ELF, nicht den Guard-Wrapper
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
mkdir -p "$TMP/h1/.lyx" "$TMP/h2" "$TMP/cwd"
printf 'name=Test Person\nemail=test@example.invalid\nkey=AAAAA-BBBBB-CCCCC-DDDDD-EEEEE\n' > "$TMP/h1/.lyx/license.key"
cd "$TMP/cwd"
HOME="$TMP/h1" "$LYXC" --check-binary "$ECHT" >"$TMP/o1" 2>&1; rc=$?
if grep -q "ungueltiger Lizenzschluessel" "$TMP/o1"; then
  if [ "$rc" -ne 0 ]; then ok "ungueltiger Schluessel -> rc $rc"; else nok "ungueltiger Schluessel gemeldet, aber rc 0"; fi
else echo "SKIP-FREI: Release-Build prueft die Lizenz vorher ($(tail -1 "$TMP/o1"))"; nok "Meldung 'ungueltiger Lizenzschluessel' blieb aus"; fi
HOME="$TMP/h2" "$LYXC" --check-binary "$ECHT" >"$TMP/o2" 2>&1; rc=$?
if [ "$rc" -eq 0 ]; then ok "ohne Lizenz rc 0 (Dev-Lauf)"; else nok "ohne Lizenz rc $rc"; fi
echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
