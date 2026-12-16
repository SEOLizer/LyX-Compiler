#!/usr/bin/env bash
# tests/rt_leck_3299_test.sh -- Speicherlecks in std.rt: Regler, RtParallelSort (#3299).
#
# Gemessen wird das WACHSTUM DER RSS (/proc/self/statm), nicht eine Invariante:
#   funktionen: 2000 Aufrufe je Funktion. Schwelle 1024 kB; vor dem Fix wuchs jede um 16 bis 35 MB.
#   regler:     3 s mit Regler (rund 30 Takte) nach 1 s Vorlauf. Schwelle 512 kB; vor dem Fix ~2,7 MB.
#   ruhig:      Gegenprobe ohne Regler, gleiche Zeit, gleiche Schwelle. Zeigt, dass der Ruhebetrieb
#               selbst nichts verbraucht (also der Regler die Quelle ist).
#   sort:       20 RtParallelSort mit n = 100000. Schwelle 2 MB; vor dem Fix ~16 MB (Hilfspuffer
#               n*8 je Aufruf, nie freigegeben). Zusaetzlich sortiert=1 (Wert, nicht nur Wachstum).
# Die Pool-Aufgabenblocke (RtSpawn) und die Feld-, Pipeline- und Teilungsbloecke sind seit
# #3315 Gegenstand von tests/rt_freigabe_3315_test.sh (Besitzzaehler je Aufgabe).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_leck_3299_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"
wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }
ULIM=4000000

AUS="$(ulimit -v $ULIM; ulimit -c 0; timeout 120 "$TMP/p" f 2>&1)"; RC=$?
if [ "$RC" -eq 0 ]; then
  for name in nutzbare budget rss druck; do
    W="$(wert "$AUS" ${name}_kB)"
    if [ -n "$W" ] && [ "$W" -le 1024 ]; then ok "$name: Wachstum $W kB je 2000 Aufrufe (Schwelle 1024)"
    else nok "$name: Wachstum '$W' kB je 2000 Aufrufe, Schwelle 1024"; fi
  done
else nok "funktionen: rc=$RC"; fi

AUS="$(ulimit -v $ULIM; ulimit -c 0; timeout 120 "$TMP/p" r 2>&1)"; RC=$?
W="$(wert "$AUS" regler_kB)"
if [ "$RC" -eq 0 ] && [ -n "$W" ] && [ "$W" -le 512 ]; then ok "Regler: Wachstum $W kB in 3 s (Schwelle 512)"
else nok "Regler: rc=$RC Wachstum '$W' kB in 3 s, Schwelle 512"; fi

AUS="$(ulimit -v $ULIM; ulimit -c 0; timeout 120 "$TMP/p" h 2>&1)"; RC=$?
W="$(wert "$AUS" ruhig_kB)"
if [ "$RC" -eq 0 ] && [ -n "$W" ] && [ "$W" -le 512 ]; then ok "Gegenprobe ohne Regler: Wachstum $W kB (Schwelle 512)"
else nok "Gegenprobe ohne Regler: rc=$RC Wachstum '$W' kB, Schwelle 512"; fi

AUS="$(ulimit -v $ULIM; ulimit -c 0; timeout 120 "$TMP/p" s 2>&1)"; RC=$?
W="$(wert "$AUS" sort_kB)"; S="$(wert "$AUS" sortiert)"
if [ "$RC" -eq 0 ] && [ "$S" = "1" ]; then ok "RtParallelSort 20x n=100000: sortiert"
else nok "RtParallelSort: rc=$RC sortiert='$S'"; fi
if [ "$RC" -eq 0 ] && [ -n "$W" ] && [ "$W" -le 2048 ]; then ok "RtParallelSort: Wachstum $W kB in 20 Sorts (Schwelle 2048)"
else nok "RtParallelSort: rc=$RC Wachstum '$W' kB, Schwelle 2048"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
