#!/usr/bin/env bash
# tests/rt_spawn_abbruch_3280_test.sh -- Abbruchpfad von RtSpawn (#3280).
#
# Scheitert der Pool-Start, bricht RtSpawn ab: rc 70, Meldung auf stderr, und der
# Aufrufer erreicht die Zeile danach nicht. Die Fehlbedingung wird ueber die
# Test-Naht RtTestStartFehler erzwungen (auf dem Host nicht anders erzeugbar).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_spawn_abbruch_3280_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

timeout 60 "$TMP/p" > "$TMP/out" 2> "$TMP/err"; RC=$?
if [ "$RC" -eq 70 ]; then ok "Start gescheitert: rc 70 (Abbruch, nicht Absturz)"
else nok "Start gescheitert: rc=$RC, erwartet 70"; fi
if grep -q "RtSpawn bricht ab" "$TMP/err"; then ok "Meldung auf stderr: $(head -1 "$TMP/err")"
else nok "keine Meldung auf stderr: '$(head -c 200 "$TMP/err")'"; fi
if ! grep -q "nicht erreicht" "$TMP/out"; then ok "Aufrufer erreicht die Zeile nach RtSpawn nicht"
else nok "Aufrufer lief weiter nach gescheitertem Start"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
