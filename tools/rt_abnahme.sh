#!/usr/bin/env bash
# tools/rt_abnahme.sh -- ein Befehl je Issue, urteilt gegen die Abnahmezeile (#3011, #3012, #3013, #3014).
#
# Aufruf:  tools/rt_abnahme.sh 3011 | 3012 | 3013 | 3014
# Exit:    0 GRUEN   1 ROT   2 NICHT MESSBAR (zu wenige CPUs, Probe laeuft nicht, Maschine unruhig)
#
# RAUSCHEN (Wahl, Begruendung): Median als Lage; Rauschen = Spannweite der MITTLEREN 60 %
# der Laeufe (das unterste und oberste Fuenftel fallen weg). Die volle Spannweite war zu
# streng: ein einziger Ausreisser (Fremdlast) machte jede Aussage rot. Gemessen wird also
# die Streuung des Kerns der Verteilung, nicht ihre Extreme.
#
# LAST: vor und nach jeder Zeitmessung wird loadavg (1 min) gelesen. Liegt sie ueber
# RT_LAST_MAX (Standard 0,25 je logischer CPU), ist das Urteil NICHT MESSBAR (rc 2), nicht rot.
# RT_LAST_PRUEFEN=0 schaltet das aus (nur fuer Tests der Logik, nicht fuer Abnahmen).
#
# 3011  Pool. (a) schiefe Last (1:100, die ersten 8 lang): Pool N=8 schneller als der statische
#       Vergleichsarm N=8 um mehr als das Rauschen. (b) Skalierungsreihe 1/2/4/8 gleiche Last:
#       Pruefsumme gleich, Beschleunigung berichtet (im Issue steht keine Zahl: kein Schwellwert).
#       (c) Leerlauf: Pool mit 8 Arbeitern, 0 Aufgaben, 10 s: CPU-Zeit (utime+stime aus
#       /proc/<pid>/stat) unter 5 % eines Kerns (Grenze RT_LEER_GRENZE=0.05, gewaehlt, weil das Issue
#       "annaehernd keine" sagt). Alle drei muessen gruen sein.
# 3012  Korn/Reduktion/Sortierung/Pipeline. (a) Automatische Korngroesse hoechstens 5 % hinter der
#       besten Hand-Korngroesse (Suchlauf ueber Korngroessen, Median je Korn). (b) Reduktion f64:
#       red= gleich fuer N=1,2,4,8. (c) Sortierung: sorted=1 und chk= gleich seriell. (d) Pipeline:
#       gefuellt=16. (e) Randfaelle: leer=0; klein und eins liefern je Lauf denselben Wert (der
#       Wert selbst steht nicht im Issue; der Test rt_parallel_3012_test.sh prueft nur Vorhandensein).
# 3013  Falsches Teilen: Zaehler im Abstand 8 Byte (dicht) gegen Zeilenabstand (zeile).
#       N=1 ohne Unterschied ueber dem Rauschen; N=8 zeile schneller ueber dem Rauschen; Differenz
#       waechst mit N. ausgerichtet=N/N (am Erzeugnis gemessen).
# 3014  Regler: Gate aus tools/regler_messung.sh (Exit-Codes uebernommen).
#
# Umgebung: SKAL_LAEUFE (Standard 11, Minimum 11), POOL_U, FALSCH_ITER, RT_LAST_MAX.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
if [ "$LAEUFE" -lt 11 ]; then echo "FEHLER: SKAL_LAEUFE=$LAEUFE, mindestens 11 verlangt" >&2; exit 2; fi
ITER="${FALSCH_ITER:-20000000}"
OUT="$ROOT/build/abnahme"
mkdir -p "$OUT"
ISSUE="${1:-}"
CPUS="$(lscpu -p=CPU --online 2>/dev/null | grep -vc '^#')"
LAST_MAX="${RT_LAST_MAX:-$(awk -v c="$CPUS" 'BEGIN { printf "%.2f", c * 0.25 }')}"
LEER_GRENZE="${RT_LEER_GRENZE:-0.05}"

ZAHL() { sed -n "s/^$1=\\([0-9-]*\\).*/\\1/p" | head -1; }
med() { sort -n | awk '{v[NR]=$1} END { if (NR) print v[int((NR+1)/2)]; else print 0 }'; }
# Spannweite der mittleren 60 % (ohne unterstes und oberstes Fuenftel)
rausch() { sort -n | awk '{v[NR]=$1} END { if (NR < 2) { print 0; exit }
  lo = int(NR * 0.2) + 1; hi = NR - int(NR * 0.2); print v[hi] - v[lo] }'; }
last1() { # fremde Last: belegte CPUs in 1 s aus /proc/stat (loadavg enthaelt die EIGENE Last der Vorlaeufe und gab "nicht messbar" auf ruhiger Maschine)
  local a b; a="$(awk 'NR==1 { t=0; for (i=2;i<=NF;i++) t+=$i; print t, $5+$6 }' /proc/stat)"; sleep 1
  b="$(awk 'NR==1 { t=0; for (i=2;i<=NF;i++) t+=$i; print t, $5+$6 }' /proc/stat)"
  awk -v a="$a" -v b="$b" -v c="$(nproc --all)" 'BEGIN { split(a, x, " "); split(b, y, " "); dt = y[1]-x[1]; if (dt <= 0) { print 0; exit } printf "%.2f", (1 - (y[2]-x[2])/dt) * c }'
}
lastpruefung() { # Ausgabe bei unruhiger Maschine: rc 2
  [ "${RT_LAST_PRUEFEN:-1}" = 0 ] && return 0
  local l; l="$(last1)"
  if awk -v l="$l" -v m="$LAST_MAX" 'BEGIN { exit !(l > m) }'; then
    echo "NICHT MESSBAR: fremde Last (belegte CPUs, 1 s) $l > $LAST_MAX (Grenze je $CPUS CPUs): andere Last, Zeiturteil ausgesetzt"
    return 1
  fi
  return 0
}
uebersetze() { # quelle, ziel
  if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/$1.lyx" -o "$OUT/$2" > "$OUT/$2.build.log" 2>&1; then
    echo "NICHT MESSBAR: $1 uebersetzt nicht: $(grep -m1 -i error "$OUT/$2.build.log")"
    return 1
  fi
}
cpus_bis() { seq -s, 0 $(( $1 - 1 )); }

case "$ISSUE" in
3011)
  if [ "$CPUS" -lt 8 ]; then echo "NICHT MESSBAR: $CPUS CPUs, Vergleich und Reihe brauchen 8"; exit 2; fi
  uebersetze rt_pool_3011_probe pool || exit 2
  lastpruefung || exit 2
  U="${POOL_U:-200000}"
  # (a) schiefe Last: Pool gegen statisch, N=8
  : > "$OUT/pool.ms"; : > "$OUT/stat.ms"; XP=""; XS=""
  for r in $(seq 1 "$LAEUFE"); do
    t0=$(date +%s%N); a="$("$OUT/pool" schief 8 "$U")"; t1=$(date +%s%N)
    echo $(( (t1 - t0) / 1000000 )) >> "$OUT/pool.ms"; XP="$(printf '%s\n' "$a" | ZAHL xor)"
    t0=$(date +%s%N); b="$("$OUT/pool" statisch 8 "$U")"; t1=$(date +%s%N)
    echo $(( (t1 - t0) / 1000000 )) >> "$OUT/stat.ms"; XS="$(printf '%s\n' "$b" | ZAHL xor)"
    if [ "$XP" != "$XS" ]; then echo "3011 ROT: Pruefsumme Pool=$XP statisch=$XS weichen ab (Ergebnis falsch)"; exit 1; fi
  done
  lastpruefung || exit 2
  PM="$(med < "$OUT/pool.ms")"; SM="$(med < "$OUT/stat.ms")"
  RP="$(rausch < "$OUT/pool.ms")"; RS="$(rausch < "$OUT/stat.ms")"
  RAUSCH=$(( RP > RS ? RP : RS ))
  echo "(a) schiefe Last, N=8, U=$U, Laeufe=$LAEUFE: Pool median=${PM} ms (Rauschen ${RP}), statisch median=${SM} ms (Rauschen ${RS}), xor=${XP}"
  A_OK=0; if [ $(( PM + RAUSCH )) -lt "$SM" ]; then A_OK=1; fi
  # (b) Skalierungsreihe gleiche Last, N=1,2,4,8; Pruefsumme gleich, Beschleunigung berichten
  BASIS=""; XREF=""; XOK=1
  for N in 1 2 4 8; do
    : > "$OUT/g$N.ms"
    for r in $(seq 1 "$LAEUFE"); do
      t0=$(date +%s%N); g="$(taskset -c "$(cpus_bis "$N")" "$OUT/pool" gleich "$N" "$U")"; t1=$(date +%s%N)
      echo $(( (t1 - t0) / 1000000 )) >> "$OUT/g$N.ms"
      X="$(printf '%s\n' "$g" | ZAHL xor)"
      if [ -z "$XREF" ]; then XREF="$X"; fi
      if [ "$X" != "$XREF" ]; then XOK=0; fi
    done
    GM="$(med < "$OUT/g$N.ms")"; GR="$(rausch < "$OUT/g$N.ms")"
    if [ -z "$BASIS" ]; then BASIS="$GM"; fi
    echo "(b) gleich N=$N: median=${GM} ms (Rauschen ${GR}), Beschleunigung $(awk -v b="$BASIS" -v m="$GM" 'BEGIN { printf "%.2f", b / m }')"
  done
  echo "(b) Pruefsumme ueber alle N gleich: $([ $XOK = 1 ] && echo ja || echo NEIN)"
  # (c) Leerlauf: Pool N=8 ohne Aufgaben, 10 s, CPU-Zeit aus /proc/<pid>/stat
  "$OUT/pool" leer 8 10 > "$OUT/leer.txt" 2>&1 &
  LP=$!
  sleep 1; T1=$(date +%s%N)
  U1="$(sed 's/.*) //' /proc/$LP/stat 2>/dev/null | awk '{print $12 + $13}')"
  sleep 8; T2=$(date +%s%N); U2="$(sed 's/.*) //' /proc/$LP/stat 2>/dev/null | awk '{print $12 + $13}')"
  wait "$LP"
  TCK="$(getconf CLK_TCK)"
  if [ -z "$U1" ] || [ -z "$U2" ]; then echo "(c) Leerlauf: Prozess vor dem Ende nicht mehr lesbar"; LEER_OK=0
  else
    FRAK="$(awk -v a="$U1" -v b="$U2" -v t="$TCK" -v x1="$T1" -v x2="$T2" 'BEGIN { printf "%.4f", ((b - a) / t) / ((x2 - x1) / 1e9) }')"
    echo "(c) Leerlauf N=8, 8 s Messfenster: CPU-Anteil ${FRAK} Kerne (Grenze ${LEER_GRENZE})"
    LEER_OK=$(awk -v f="$FRAK" -v g="$LEER_GRENZE" 'BEGIN { print (f <= g) ? 1 : 0 }')
  fi
  if [ "$A_OK" = 1 ] && [ "$XOK" = 1 ] && [ "$LEER_OK" = 1 ]; then
    echo "3011 GRUEN: (a) Pool schneller als statisch ueber dem Rauschen, (b) Pruefsumme gleich, (c) Leerlauf unter Grenze"; exit 0
  fi
  echo "3011 ROT: a=$A_OK b=$XOK c=$LEER_OK (1 = erfuellt)"; exit 1
  ;;
3012)
  if [ "$CPUS" -lt 8 ]; then echo "NICHT MESSBAR: $CPUS CPUs, Reihe braucht 8"; exit 2; fi
  uebersetze rt_parallel_3012_probe par || exit 2
  OK=1
  # (b) Reduktion f64 gleich fuer N=1,2,4,8
  RED=""; for N in 1 2 4 8; do R="$("$OUT/par" red "$N" 0 200000 | ZAHL red)"; RED="$RED $R"; done
  RIST="$(echo $RED | tr ' ' '\n' | sort -u | wc -l)"
  echo "(b) red= fuer N=1,2,4,8:$RED -> $([ "$RIST" = 1 ] && echo gleich || echo VERSCHIEDEN)"
  [ "$RIST" = 1 ] || OK=0
  # (c) Sortierung gegen seriell
  SER="$("$OUT/par" seriell 200000 | sed -n 's/.*chk=\(.*\)/\1/p')"
  for N in 1 2 4 8; do
    S="$("$OUT/par" sort "$N" 200000)"
    SORT="$(printf '%s\n' "$S" | ZAHL sorted)"; SCHK="$(printf '%s\n' "$S" | sed -n 's/.*chk=\(.*\)/\1/p')"
    if [ "$SORT" != 1 ] || [ "$SCHK" != "$SER" ]; then echo "(c) Sortierung N=$N: sorted=$SORT chk=$SCHK, seriell chk=$SER -> FALSCH"; OK=0; fi
  done
  [ "$OK" = 1 ] && echo "(c) Sortierung N=1,2,4,8: sorted=1 und chk gleich seriell"
  # (d) Pipeline begrenzt
  PG="$("$OUT/par" pipe | ZAHL gefuellt)"
  echo "(d) Pipeline gefuellt=${PG} (Soll 16)"; [ "$PG" = 16 ] || OK=0
  # (e) Randfaelle
  RA1="$("$OUT/par" rand 4)"; RA2="$("$OUT/par" rand 4)"
  L1="$(printf '%s\n' "$RA1" | ZAHL leer)"
  echo "(e) Randfaelle: leer=${L1} (Soll 0); $(printf '%s\n' "$RA1")"
  [ "$L1" = 0 ] || OK=0
  [ "$(printf '%s\n' "$RA1" | sed 's/^leer=[^ ]* //')" = "$(printf '%s\n' "$RA2" | sed 's/^leer=[^ ]* //')" ] || { echo "(e) Randfaelle nicht reproduzierbar"; OK=0; }
  # (a) Korn: Suchlauf ueber Hand-Korngroessen, automatische Korngroesse dagegen
  lastpruefung || exit 2
  NW=2000000
  : > "$OUT/auto.ms"
  for r in $(seq 1 "$LAEUFE"); do
    t0=$(date +%s%N); "$OUT/par" for 8 0 "$NW" > /dev/null; t1=$(date +%s%N)
    echo $(( (t1 - t0) / 1000000 )) >> "$OUT/auto.ms"
  done
  AM="$(med < "$OUT/auto.ms")"
  BEST=""; BESTK=""
  for K in 64 1024 16384 131072 262144; do
    : > "$OUT/k$K.ms"
    for r in $(seq 1 "$LAEUFE"); do
      t0=$(date +%s%N); "$OUT/par" for 8 "$K" "$NW" > /dev/null; t1=$(date +%s%N)
      echo $(( (t1 - t0) / 1000000 )) >> "$OUT/k$K.ms"
    done
    KM="$(med < "$OUT/k$K.ms")"
    echo "(a) Hand-Korn $K: median=${KM} ms"
    if [ -z "$BEST" ] || [ "$KM" -lt "$BEST" ]; then BEST="$KM"; BESTK="$K"; fi
  done
  echo "(a) automatisch: median=${AM} ms, bestes Hand-Korn $BESTK: ${BEST} ms, Verhaeltnis $(awk -v a="$AM" -v b="$BEST" 'BEGIN { printf "%.3f", a / b }') (Grenze 1,05)"
  if [ $(( AM * 100 )) -le $(( BEST * 105 )) ]; then echo "(a) automatische Korngroesse innerhalb 5 %"; else echo "(a) automatische Korngroesse ZU WEIT hinter dem besten Hand-Korn"; OK=0; fi
  lastpruefung || exit 2
  if [ "$OK" = 1 ]; then echo "3012 GRUEN: (a)-(e) erfuellt"; exit 0; fi
  echo "3012 ROT: mindestens eine Zeile nicht erfuellt (siehe oben)"; exit 1
  ;;
3013)
  if [ "$CPUS" -lt 8 ]; then echo "NICHT MESSBAR: $CPUS CPUs, Reihe braucht 8"; exit 2; fi
  uebersetze rt_falsch_3013_probe falsch || exit 2
  lastpruefung || exit 2
  echo "3013 falsches Teilen, ITER=$ITER, Laeufe=$LAEUFE (Wanduhr je Lauf in ms; Median, Rauschen = mittlere 60 %)"
  GAP=""
  for n in 1 2 4 8; do
    cpus="$(cpus_bis "$n")"
    : > "$OUT/d.$n"; : > "$OUT/z.$n"; : > "$OUT/aus.$n"
    for r in $(seq 1 "$LAEUFE"); do
      for art in dicht zeile; do
        t0=$(date +%s%N)
        a="$(taskset -c "$cpus" "$OUT/falsch" "$n" "$art" "$ITER")"
        t1=$(date +%s%N)
        summe="$(printf '%s\n' "$a" | ZAHL summe)"
        if [ "$summe" != "$(( n * ITER ))" ]; then echo "3013 ROT: $art N=$n summe=$summe statt $(( n * ITER )) (Arbeit falsch)"; exit 1; fi
        if [ "$art" = zeile ]; then
          echo $(( (t1 - t0) / 1000000 )) >> "$OUT/z.$n"
          printf '%s\n' "$a" | sed -n 's/^ausgerichtet=\([0-9]*\)\/.*/\1/p' >> "$OUT/aus.$n"
        else
          echo $(( (t1 - t0) / 1000000 )) >> "$OUT/d.$n"
        fi
      done
    done
    DM="$(med < "$OUT/d.$n")"; DR="$(rausch < "$OUT/d.$n")"
    ZM="$(med < "$OUT/z.$n")"; ZR="$(rausch < "$OUT/z.$n")"
    AUS="$(sort -u "$OUT/aus.$n" | paste -sd, -)"
    echo "  N=$n dicht=${DM} ms (Rauschen ${DR})  zeile=${ZM} ms (Rauschen ${ZR})  ausgerichtet=${AUS}/$n"
    GAP="$GAP $n:$(( DM - ZM )):$(( DR > ZR ? DR : ZR ))"
  done
  lastpruefung || exit 2
  DIFF1=$(echo "$GAP" | awk '{split($1,a,":"); print a[2]}'); RAU1=$(echo "$GAP" | awk '{split($1,a,":"); print a[3]}')
  DIFF8=$(echo "$GAP" | awk '{split($4,a,":"); print a[2]}'); RAU8=$(echo "$GAP" | awk '{split($4,a,":"); print a[3]}')
  D2=$(echo "$GAP" | awk '{split($2,a,":"); print a[2]}'); D4=$(echo "$GAP" | awk '{split($3,a,":"); print a[2]}')
  ABS1=$(( DIFF1 < 0 ? -DIFF1 : DIFF1 ))
  if [ "$ABS1" -le "$RAU1" ] && [ "$DIFF8" -gt "$RAU8" ] && [ "$D4" -gt "$D2" ] && [ "$DIFF8" -gt "$D4" ]; then
    echo "3013 GRUEN: kein Unterschied bei N=1, Unterschied bei N=8 ueber dem Rauschen, mit N wachsend"; exit 0
  fi
  echo "3013 ROT: Urteil nicht erfuellt (N=1 Differenz $DIFF1 bei Rauschen $RAU1; N=2 $D2, N=4 $D4; N=8 $DIFF8 bei $RAU8)"; exit 1
  ;;
3014)
  "$ROOT/tools/regler_messung.sh"; RC=$?
  case "$RC" in
    0) echo "3014 GRUEN: Gate erfuellt"; exit 0 ;;
    1) echo "3014 ROT: Gate nicht erfuellt -- Regler bleibt aus"; exit 1 ;;
    *) echo "3014 NICHT MESSBAR (rc=$RC)"; exit 2 ;;
  esac
  ;;
*)
  echo "Aufruf: tools/rt_abnahme.sh 3011|3012|3013|3014"; exit 2 ;;
esac
