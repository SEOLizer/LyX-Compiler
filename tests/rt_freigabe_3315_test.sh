#!/usr/bin/env bash
# tests/rt_freigabe_3315_test.sh -- Freigabe-API von std.rt (#3315).
#
# Wachstum (RSS, /proc/self/statm) je 100000 Aufrufe, Schwelle 1024 kB. Vor dem Fix
# (Basisbaum, nur RtJoin) wuchs RtSpawn um 5,1 MB, RtFeldNeu um 23,5 MB, die Pipeline
# um 21,4 MB, RtParallelReduce um 33,8 MB und RtZeilenlaenge um 11,2 MB (Messung
# am Basisbaum, siehe Bericht zu #3315). Der Test selbst ruft die neue API auf und ist
# vor dem Fix schon an der Uebersetzung rot.
#
# Wert und Wirkung unter Last: 20000 Aufgaben in Staepeln, je Aufgabe eine Zelle
# (einmal=1 heisst: jede genau einmal). falsch=0: nie lief ein fremder Block, der durch
# Wiederverwendung eines freigegebenen Handles entstand. Die Gefahrprobe (Modus g)
# zeigt bei naiver Freigabe nach RtJoin 2200 bis 2900 fremde Ausfuehrungen je 5000
# Runden; mit Besitzzaehler 0. Laeufe auf dem Host und unter taskset auf min(nproc,8)
# CPUs, je dreimal.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_freigabe_3315_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i 'error' "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }
ULIM=4000000
K=$(nproc); [ "$K" -gt 8 ] && K=8
MASKE="0-$((K-1))"

wachstum() { # $1 Modus, $2 Name der Kennzahl, $3 Bezeichnung
  local aus rc w
  aus="$(ulimit -v $ULIM; ulimit -c 0; timeout 120 "$TMP/p" "$1" 2>&1)"; rc=$?
  w="$(wert "$aus" "$2")"
  if [ "$rc" -eq 0 ] && [ -n "$w" ] && [ "$w" -le 1024 ]; then ok "$3: Wachstum $w kB je 100000 Aufrufe (Schwelle 1024)"
  else nok "$3: rc=$rc Wachstum '$w' kB je 100000 Aufrufe, Schwelle 1024"; fi
}
wachstum s spawn_kB "RtSpawn + RtAufgabeFreigeben"
wachstum f feld_kB "RtFeldNeu + RtFeldFreigeben"
wachstum p pipe_kB "RtPipelineNeu + RtPipelineFrei"
wachstum w reduce_kB "RtParallelReduce (Teilung, Slot, Wurzel)"
wachstum z topo_kB "RtZeilenlaenge (Traeger der Topologie)"

# Masken: alle min(nproc,8) CPUs; mit sechs oder mehr CPUs zusaetzlich eine Luecke (0,1,4,5).
MASKEN="$MASKE"
[ "$(nproc)" -ge 6 ] && MASKEN="$MASKEN 0,1,4,5"

for maske in $MASKEN; do
  for lauf in 1 2 3; do
    AUS="$(ulimit -v $ULIM; ulimit -c 0; timeout 300 taskset -c "$maske" "$TMP/p" u 2>&1)"; RC=$?
    E="$(wert "$AUS" einmal)"; F="$(wert "$AUS" falsch)"
    if [ "$RC" -eq 0 ] && [ "$E" = "1" ] && [ "$F" = "0" ]; then ok "Last taskset -c $maske, Lauf $lauf: 20000 Aufgaben je genau einmal, falsch=0"
    else nok "Last taskset -c $maske, Lauf $lauf: rc=$RC einmal='$E' falsch='$F'"; fi
    AUS="$(ulimit -v $ULIM; ulimit -c 0; timeout 300 taskset -c "$maske" "$TMP/p" g 2>&1)"; RC=$?
    E="$(wert "$AUS" einmal)"; F="$(wert "$AUS" falsch)"
    if [ "$RC" -eq 0 ] && [ "$E" = "1" ] && [ "$F" = "0" ]; then ok "Gefahr taskset -c $maske, Lauf $lauf: 5000 Runden ohne fremde Ausfuehrung"
    else nok "Gefahr taskset -c $maske, Lauf $lauf: rc=$RC einmal='$E' falsch='$F'"; fi
  done
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
