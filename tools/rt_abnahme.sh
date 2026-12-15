#!/usr/bin/env bash
# tools/rt_abnahme.sh -- ein Befehl je Issue, urteilt gegen die Abnahmezeile (#3011, #3013, #3014).
#
# Aufruf:  tools/rt_abnahme.sh 3011 | 3013 | 3014
# Exit:    0 GRUEN   1 ROT   2 NICHT MESSBAR (zu wenige CPUs oder Probe laeuft nicht)
#
# Jede Zahl steht im Klartext. Median ueber SKAL_LAEUFE Laeufe (Standard 11), Rauschen =
# Spannweite der Laeufe der Vergleichsseite. Ein Gewinn unter dem Rauschen ist kein Gewinn.
#
# 3011  Schiefe Last (Aufgaben 1:100, die ersten 8 lang): Work-Stealing-Pool (N=8) muss
#       hinter dem statischen Vergleichsarm (N=8 Threads, Blockaufteilung) zurueckbleiben
#       lassen, also schneller sein, um mehr als das Rauschen. Pruefsummen gleich.
#       Die Skalierungsreihe 1/2/4/8 liefert tools/skalierung.sh (Lastform ohne Pool, nicht
#       hier); Verklemmung und Belastungslauf: tests/rt_pool_3011_test.sh.
# 3013  Falsches Teilen: Zaehler im Abstand 8 Byte (dicht) gegen Zeilenabstand (zeile).
#       Erwartung: bei N=1 kein Unterschied ueber das Rauschen; bei N=8 zeile schneller
#       als dicht ueber das Rauschen; die Differenz waechst mit N (N=2 < N=4 < N=8, jeweils
#       Median). Zeilenausrichtung am Erzeugnis: ausgerichtet=N/N.
# 3014  Regler: Gate aus tools/regler_messung.sh (Exit-Codes uebernommen).
#
# Fuer 3012 (Korngroesse, Reduktion, Sortierung, Pipeline) gibt es kein Urteil hier:
# offen, siehe Folge-Text im Bericht.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
ITER="${FALSCH_ITER:-20000000}"
OUT="$ROOT/build/abnahme"
mkdir -p "$OUT"
ISSUE="${1:-}"

ZAHL_ZEILE() { sed -n "s/^$1=\\([0-9-]*\\).*/\\1/p" | head -1; }
med() { sort -n | awk '{v[NR]=$1} END {print v[int((NR+1)/2)]}'; }
spanne() { sort -n | awk 'NR==1{lo=$1} {hi=$1} END {print hi-lo}'; }
logischeCpus() { lscpu -p=CPU --online 2>/dev/null | grep -v '^#' | wc -l; }

uebersetze() { # quelle, ziel -> 0 ok, sonst 2
  if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/$1.lyx" -o "$OUT/$2" > "$OUT/$2.build.log" 2>&1; then
    echo "NICHT MESSBAR: $1 uebersetzt nicht: $(grep -m1 -i error "$OUT/$2.build.log")"
    return 2
  fi
}

case "$ISSUE" in
3011)
  CPUS="$(logischeCpus)"
  if [ "$CPUS" -lt 8 ]; then echo "NICHT MESSBAR: $CPUS CPUs, Vergleich braucht 8"; exit 2; fi
  uebersetze rt_pool_3011_probe pool || exit 2
  U="${POOL_U:-200000}"
  : > "$OUT/pool.ms"; : > "$OUT/stat.ms"
  XP=""; XS=""
  for r in $(seq 1 "$LAEUFE"); do
    t0=$(date +%s%N); a="$("$OUT/pool" schief 8 "$U")"; t1=$(date +%s%N)
    echo $(( (t1 - t0) / 1000000 )) >> "$OUT/pool.ms"; XP="$(printf '%s\n' "$a" | ZAHL_ZEILE xor)"
    t0=$(date +%s%N); b="$("$OUT/pool" statisch 8 "$U")"; t1=$(date +%s%N)
    echo $(( (t1 - t0) / 1000000 )) >> "$OUT/stat.ms"; XS="$(printf '%s\n' "$b" | ZAHL_ZEILE xor)"
    if [ "$XP" != "$XS" ]; then echo "3011 ROT: Pruefsumme Pool=$XP statisch=$XS weichen ab (Ergebnis falsch)"; exit 1; fi
  done
  PM="$(med < "$OUT/pool.ms")"; SM="$(med < "$OUT/stat.ms")"
  RP="$(spanne < "$OUT/pool.ms")"; RS="$(spanne < "$OUT/stat.ms")"
  RAUSCH=$(( RP > RS ? RP : RS ))
  echo "3011 schiefe Last, N=8, U=$U, Laeufe=$LAEUFE"
  echo "  Pool (Work-Stealing)  median=${PM} ms  Rauschen=${RP} ms  xor=${XP}"
  echo "  statisch (Blockteilung) median=${SM} ms  Rauschen=${RS} ms  xor=${XS}"
  if [ $(( PM + RAUSCH )) -lt "$SM" ]; then echo "3011 GRUEN: Pool schneller als statisch um mehr als das Rauschen ($(( SM - PM )) ms)"; exit 0; fi
  echo "3011 ROT: Pool nicht schneller als statisch ueber dem Rauschen (${RAUSCH} ms)"; exit 1
  ;;
3013)
  CPUS="$(logischeCpus)"
  if [ "$CPUS" -lt 8 ]; then echo "NICHT MESSBAR: $CPUS CPUs, Reihe braucht 8"; exit 2; fi
  uebersetze rt_falsch_3013_probe falsch || exit 2
  echo "3013 falsches Teilen, ITER=$ITER, Laeufe=$LAEUFE (Wanduhr je Lauf in ms, Median)"
  GAP=""
  for n in 1 2 4 8; do
    cpus="$(seq -s, 0 $((n - 1)))"
    : > "$OUT/d.$n"; : > "$OUT/z.$n"; : > "$OUT/aus.$n"
    for r in $(seq 1 "$LAEUFE"); do
      for art in dicht zeile; do
        t0=$(date +%s%N)
        a="$(taskset -c "$cpus" "$OUT/falsch" "$n" "$art" "$ITER")"
        t1=$(date +%s%N)
        summe="$(printf '%s\n' "$a" | ZAHL_ZEILE summe)"
        if [ "$summe" != "$(( n * ITER ))" ]; then echo "3013 ROT: $art N=$n summe=$summe statt $(( n * ITER )) (Arbeit falsch)"; exit 1; fi
        if [ "$art" = zeile ]; then
          echo $(( (t1 - t0) / 1000000 )) >> "$OUT/z.$n"
          printf '%s\n' "$a" | sed -n 's/^ausgerichtet=\([0-9]*\)\/.*/\1/p' >> "$OUT/aus.$n"
        else
          echo $(( (t1 - t0) / 1000000 )) >> "$OUT/d.$n"
        fi
      done
    done
    DM="$(med < "$OUT/d.$n")"; DR="$(spanne < "$OUT/d.$n")"
    ZM="$(med < "$OUT/z.$n")"; ZR="$(spanne < "$OUT/z.$n")"
    AUS="$(sort -u "$OUT/aus.$n" | paste -sd, -)"
    echo "  N=$n dicht=${DM} ms (Rauschen ${DR})  zeile=${ZM} ms (Rauschen ${ZR})  ausgerichtet=${AUS}/$n"
    GAP="$GAP $n:$(( DM - ZM )):$(( DR > ZR ? DR : ZR ))"
  done
  echo "  Abstand dicht-zeile je N (N:Differenz_ms:Rauschen_ms):$GAP"
  # Urteil: N=1 ohne Unterschied ueber das Rauschen; N=8 zeile schneller ueber das Rauschen
  # und Differenz waechst mit N. Die Zahlen oben stehen fuer den Blick des Menschen.
  DIFF1=$(echo "$GAP" | awk '{split($1,a,":"); print a[2]}')
  RAU1=$(echo "$GAP" | awk '{split($1,a,":"); print a[3]}')
  DIFF8=$(echo "$GAP" | awk '{split($4,a,":"); print a[2]}')
  RAU8=$(echo "$GAP" | awk '{split($4,a,":"); print a[3]}')
  D2=$(echo "$GAP" | awk '{split($2,a,":"); print a[2]}')
  D4=$(echo "$GAP" | awk '{split($3,a,":"); print a[2]}')
  ABS1=$(( DIFF1 < 0 ? -DIFF1 : DIFF1 ))
  if [ "$ABS1" -le "$RAU1" ] && [ "$DIFF8" -gt "$RAU8" ] && [ "$D4" -gt "$D2" ] && [ "$DIFF8" -gt "$D4" ]; then
    echo "3013 GRUEN: kein Unterschied bei N=1, Unterschied bei N=8 ueber dem Rauschen, mit N wachsend"
    exit 0
  fi
  echo "3013 ROT: Urteil nicht erfuellt (N=1 Differenz $DIFF1 bei Rauschen $RAU1; N=8 $DIFF8 bei $RAU8; N=2 $D2, N=4 $D4)"
  exit 1
  ;;
3014)
  "$ROOT/tools/regler_messung.sh"; RC=$?
  case "$RC" in
    0) echo "3014 GRUEN: Gate erfuellt (Formen wie in tools/regler_messung.sh)"; exit 0 ;;
    1) echo "3014 ROT: Gate nicht erfuellt -- Regler bleibt aus"; exit 1 ;;
    *) echo "3014 NICHT MESSBAR (rc=$RC)"; exit 2 ;;
  esac
  ;;
*)
  echo "Aufruf: tools/rt_abnahme.sh 3011|3013|3014   (3012 ist nicht geliefert, siehe Bericht)"
  exit 2
  ;;
esac
