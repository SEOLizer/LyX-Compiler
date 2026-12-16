#!/usr/bin/env bash
# tests/rt_fehler_3298_test.sh -- std.rt vor dem Pool-Start und Fehlerwert von RtParallelReduce (#3298).
#
# aktiv/zaehl/reglerab: vor RtStart lesen oder setzen die Zustandsfunktionen nichts (kein Zugriff auf
#                 Null). Erwartet -1, 0 und Rueckkehr. Vor dem Fix: Speicherzugriffsfehler (rc 139).
# start:          Pool-Start gescheitert (RtTestStartFehler): RtParallelFor, RtParallelSort und
#                 RtParallelReduce melden denselben Fehlerwert -1. Vor dem Fix gab Reduce 0 zurueck.
# ok:             Pool laeuft: Reduce mit Korngroesse 2 liefert 45 (Gegenprobe: der Fehlerwert ist nicht
#                 die Summe, und die Summe bleibt richtig).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_fehler_3298_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"
wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }

AUS="$(ulimit -v 4000000; timeout 60 "$TMP/p" aktiv 2>&1)"; RC=$?
if [ "$RC" -eq 0 ] && [ "$(wert "$AUS" aktiv)" = "-1" ]; then ok "RtAktiv vor RtStart: -1, rc 0"
else nok "RtAktiv vor RtStart: rc=$RC aktiv='$(wert "$AUS" aktiv)'"; fi

AUS="$(ulimit -v 4000000; timeout 60 "$TMP/p" zaehl 2>&1)"; RC=$?
if [ "$RC" -eq 0 ] && [ "$(wert "$AUS" aend)" = "0" ]; then ok "RtReglerAenderungen vor RtStart: 0, rc 0"
else nok "RtReglerAenderungen vor RtStart: rc=$RC aend='$(wert "$AUS" aend)'"; fi

AUS="$(ulimit -v 4000000; timeout 60 "$TMP/p" reglerab 2>&1)"; RC=$?
if [ "$RC" -eq 0 ] && [ "$(wert "$AUS" aus)" = "ok" ]; then ok "RtReglerAus vor RtStart kehrt zurueck, rc 0"
else nok "RtReglerAus vor RtStart: rc=$RC aus='$(wert "$AUS" aus)'"; fi

AUS="$(ulimit -v 4000000; timeout 60 "$TMP/p" start 2>&1)"; RC=$?
F="$(wert "$AUS" for)"; S="$(wert "$AUS" sort)"; R="$(wert "$AUS" red)"
if [ "$RC" -eq 0 ] && [ "$F" = "-1" ] && [ "$S" = "-1" ] && [ "$R" = "-1" ]; then
  ok "Pool-Start gescheitert: For, Sort, Reduce einheitlich -1"
else nok "Pool-Start gescheitert: rc=$RC for='$F' sort='$S' red='$R' (erwartet -1 je Muster)"; fi

AUS="$(ulimit -v 4000000; timeout 60 "$TMP/p" ok 2>&1)"; RC=$?
if [ "$RC" -eq 0 ] && [ "$(wert "$AUS" red)" = "45" ]; then ok "Pool laeuft: Reduce 0..9 = 45"
else nok "Pool laeuft: rc=$RC red='$(wert "$AUS" red)' (erwartet 45)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
