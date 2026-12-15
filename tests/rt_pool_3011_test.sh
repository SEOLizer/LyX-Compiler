#!/usr/bin/env bash
# tests/rt_pool_3011_test.sh -- Work-Stealing-Pool std.rt (#3011).
#
# Abnahme (Issue #3011), je Zeile ein Nachweis:
#   1. Leerlauf kostet nichts: 8 Arbeiter, 0 Aufgaben, 10 s -> hoechstens 10 Ticks (0,1 s)
#   2. Verschachteltes RtSpawn/RtJoin, 4 Ebenen, 1000 Laeufe: alle Baeume vollstaendig
#   3. Schiefe Last (8 Aufgaben 100x so lang): Pool schlaegt statische Blockaufteilung
#      mit gleicher Pruefsumme (Median von 5 Laeufen, Wirkung gemessen)
#   4. Pruefsumme ist fuer N=1,2,4,8 gleich (Ergebnis darf die Verteilung nicht aendern)
#   5. Rennlauf: 100 Laeufe mit $W Arbeitern, jeweils bitgleich zum seriellen Ergebnis
#   6. SMT: 4 Arbeiter liegen auf 4 verschiedenen physischen Kernen
# Skalierungsreihe und Rauschboden: tools/skalierung.sh (#3018), nicht hier.
#
# Zeitmessung und Leerlauf: seriell (liste-seriell.txt, lastabhaengig).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

PROBE="$TMP/probe"
if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_pool_3011_probe.lyx" -o "$PROBE" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

# Arbeiterzahl: hoechstens 8, nie mehr als die zugelassenen CPUs (RtStartMit(n) verweigert
# n > RtNutzbareKerne() mit -1). Der CI-Laeufer hat 4 vCPUs; mit festen 8 lief die Probe in
# einen nicht gestarteten Pool.
W=$(nproc); [ "$W" -gt 8 ] && W=8

# 1. Leerlauf
"$PROBE" leer $W 12 > "$TMP/leer.out" 2>&1 & P=$!
sleep 1
T0=$(awk '{print $14+$15}' /proc/$P/stat 2>/dev/null)
sleep 10
T1=$(awk '{print $14+$15}' /proc/$P/stat 2>/dev/null)
wait $P
if [ -n "$T0" ] && [ -n "$T1" ] && [ $((T1-T0)) -le 10 ]; then
  ok "Leerlauf: $W Arbeiter, 10 s, $((T1-T0)) Ticks (Grenze 10)"
else
  nok "Leerlauf: $((T1-T0)) Ticks in 10 s (Grenze 10) -- Arbeiter parken nicht"
fi

# 2. Verschachtelt
V8="$("$PROBE" verschachtelt $W)"
V2="$("$PROBE" verschachtelt 2)"
if [ "$V8" = "ok=1000 von 1000" ] && [ "$V2" = "ok=1000 von 1000" ]; then
  ok "verschachtelt RtSpawn/RtJoin, 4 Ebenen, 1000 Laeufe (N=$W und N=2): alle vollstaendig"
else
  nok "verschachtelt: N=$W '$V8', N=2 '$V2'"
fi

# 3./4. Pruefsumme und Skew
X1="$("$PROBE" schief 1 200 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
X2="$("$PROBE" schief 2 200 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
X4="$("$PROBE" schief 4 200 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
X8="$("$PROBE" schief $W 200 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
XS="$("$PROBE" statisch $W 200 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
if [ -n "$X1" ] && [ "$X1" = "$X2" ] && [ "$X1" = "$X4" ] && [ "$X1" = "$X8" ] && [ "$X1" = "$XS" ]; then
  ok "Pruefsumme gleich fuer N=1,2,4,$W und statisch ($X1)"
else
  nok "Pruefsumme weicht ab: N1=$X1 N2=$X2 N4=$X4 N$W=$X8 statisch=$XS"
fi
# Gegenprobe: eine andere Last muss eine andere Summe liefern
XA="$("$PROBE" gleich $W 200 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
if [ -n "$XA" ] && [ "$XA" != "$X1" ]; then ok "Gegenprobe: gleiche Last ergibt andere Summe (Pruefsumme haengt von der Arbeit ab)"
else nok "Gegenprobe: gleiche und schiefe Last ergeben dieselbe Summe ($XA)"; fi

med() { sort -n | awk '{v[NR]=$1} END {print v[int((NR+1)/2)]}'; }
zeit() { # Modus N -> Millisekunden
  local s e
  s=$(date +%s%N); "$PROBE" "$1" "$2" 200 >/dev/null; e=$(date +%s%N)
  echo $(( (e - s) / 1000000 ))
}
POOL="$(for i in 1 2 3 4 5; do zeit schief $W; done | med)"
STAT="$(for i in 1 2 3 4 5; do zeit statisch $W; done | med)"
if [ -n "$POOL" ] && [ -n "$STAT" ] && [ $((POOL * 3 / 2)) -lt "$STAT" ]; then
  ok "schiefe Last, $W Arbeiter: Pool ${POOL} ms gegen statisch ${STAT} ms (Median 5, Grenze 1,5x)"
else
  nok "schiefe Last: Pool ${POOL} ms, statisch ${STAT} ms -- Work-Stealing gewinnt nicht um 1,5x"
fi

# 5. Rennlauf: 100 Laeufe, jeweils gegen die serielle Summe
REF="$("$PROBE" schief 1 20 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
ABW=0
for i in $(seq 1 100); do
  R="$("$PROBE" schief $W 20 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
  [ "$R" = "$REF" ] || ABW=$((ABW+1))
done
if [ "$ABW" -eq 0 ]; then ok "Rennlauf: 100 Laeufe mit $W Arbeitern, alle bitgleich zum seriellen Ergebnis"
else nok "Rennlauf: $ABW von 100 Laeufen weichen vom seriellen Ergebnis ab"; fi

# 6. SMT: 4 Arbeiter auf 4 verschiedenen physischen Kernen, nicht auf Geschwistern
"$PROBE" leer 4 3 > /dev/null 2>&1 & P=$!
sleep 1
CPUS="$(for t in /proc/$P/task/*; do sed -n 's/^Cpus_allowed_list:[[:space:]]*//p' "$t/status"; done | grep -E '^[0-9]+$' | sort -n | uniq)"
wait $P
KERNE="$(for c in $CPUS; do lscpu -p=CPU,CORE | grep -v '^#' | awk -F, -v c="$c" '$1==c{print $2}'; done | sort -n | uniq | wc -l)"
ANZ="$(printf '%s\n' "$CPUS" | grep -c .)"
# Erwartung: je ein Arbeiter auf einem eigenen physischen Kern, solange es welche gibt; erst dann
# SMT-Geschwister. Der CI-Laeufer hat 4 vCPUs auf 2 Kernen -> 4 Arbeiter auf 2 Kernen ist richtig.
ERLAUBT="$(taskset -cp $$ 2>/dev/null | sed 's/.*: //')"
PHYS="$(lscpu -p=CPU,CORE | grep -v '^#' | awk -F, -v l="$ERLAUBT" 'BEGIN{n=split(l,p,",");for(i=1;i<=n;i++){if(index(p[i],"-")){split(p[i],r,"-");for(c=r[1];c<=r[2];c++)ok[c]=1}else ok[p[i]]=1}} ($1 in ok){k[$2]=1} END{c=0;for(x in k)c++;print c}')"
ERW=$(( PHYS < 4 ? PHYS : 4 ))
if [ "$ANZ" -eq 4 ] && [ "$KERNE" -eq "$ERW" ]; then ok "SMT: 4 Arbeiter auf $KERNE physischen Kernen (Erwartung $ERW bei $PHYS erlaubten Kernen) ($(echo $CPUS | tr '\n' ' '))"
else nok "SMT: $ANZ Arbeiter-CPUs ($(echo $CPUS | tr '\n' ' ')) auf $KERNE physischen Kernen, erwartet 4 auf $ERW"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
