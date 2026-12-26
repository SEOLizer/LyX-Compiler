#!/usr/bin/env bash
# tools/dec_leistung.sh — #3698: @decision(exact) gegen den handgeschriebenen
# Vergleich `raw >= 203`, x86-64. Kein Test und kein Zeiturteil: gedruckt
# werden Messwerte mit Streuung und Last.
#   bash tools/dec_leistung.sh [laeufe]      (Vorgabe 9; LYXC=..., N=...)
# Befehlszahl ueber `perf stat` (lastunabhaengig), Zeit als Median/min/max der
# Laeufe in ns je Entscheidung (abwechselnd gemessen, an einen Kern gebunden).
# "latenz": die naechste Eingabe haengt am Ergebnis der vorigen Entscheidung.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${1:-9}"
N="${N:-2000000}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# name | Profil | Bedingung mit Praefix | Zusatz im Rumpf
VARIANTEN=(
  "hand|precision, bits: 53|if (raw >= 203)|"
  "dec|precision, bits: 53|@decision(exact) if (degrees(raw) >= 20.3)|"
  "wert|precision, bits: 53|if (degrees(raw) >= 20.3)|"
  "hand+anzeige|precision, bits: 53|if (raw >= 203)|anzeige := anzeige + degrees(raw);"
  "dec+anzeige|precision, bits: 53|@decision(exact) if (degrees(raw) >= 20.3)|anzeige := anzeige + degrees(raw);"
  "adaptiv-unmarkiert(falsch)|adaptive, bits: 24, max_bits: 53|if (degrees(raw) >= 20.3)|"
  "adaptiv-markiert|adaptive, bits: 24, max_bits: 53|@decision(exact) if (degrees(raw) >= 20.3)|"
  # #3703: Grad 2. "hand-p" ist allein der exakte Ersatzweg.
  "quadrat-hand-p|precision, bits: 53|if (10 * raw * raw >= 490)|"
  "quadrat-filter|precision, bits: 53|@decision(exact) if (quadrat(raw) >= 4.9)|"
  "quadrat-wert|precision, bits: 53|if (quadrat(raw) >= 4.9)|"
  "quadrat-filter-adaptiv|adaptive, bits: 24, max_bits: 53|@decision(exact) if (quadrat(raw) >= 4.9)|"
)
# Eingabeklassen: Ausdruck fuer die Eingabe aus dem Zustand s
# "filtergleich" (x = 7, 7*7/10 = 4.9) ist der unguenstigste Pfad des Filters:
# zwei Aufrufe und danach P(x).
declare -A EINGABE=( [gleich]='(s % 2001) - 1000' [schwellennah]='202 + (s % 3)' [gleichheit]='basis + (s % 1)' [filtergleich]='7 + (s % 1)' )

prog() { # datei profil bedingung zusatz eingabe kette
  local schritt='s := (s * 1103515245 + 12345) & 2147483647;'
  [ "$6" = latenz ] && schritt='s := (s * 1103515245 + 12345 + treffer - alt) & 2147483647; alt := treffer;'
  cat > "$1" <<LYX
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: $2)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: $2)
fn quadrat(raw: Raw): f64 { var x: num := raw as num; return (x * x / 10) as f64; }
fn lauf(n: int64, basis: int64): int64 {
  var i: int64 := 0; var s: int64 := 1; var treffer: int64 := 0; var alt: int64 := 0;
  var anzeige: f64 := 0.0;
  while (i < n) {
    $schritt
    var v: int64 := $5;
    var raw: Raw := v;
    $4
    $3 { treffer := treffer + 1; }
    i := i + 1;
  }
  return treffer + ((anzeige * 0.0) as int64) + alt * 0;
}
fn main(): int64 { PrintInt(lauf($N, 203)); return 0; }
LYX
}

echo "Rechner: $(uname -m), $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ //')"
echo "Last vorher: $(cut -d' ' -f1-3 /proc/loadavg), $(nproc) Kerne; N=$N, Laeufe=$LAEUFE"

echo; echo "== Uebersetzung (ms, Median aus 5), Dateigroesse, Rahmen von lauf() (Byte)"
for v in "${VARIANTEN[@]}"; do
  IFS='|' read -r name prof bed zus <<<"$v"
  prog "$TMP/p.lyx" "$prof" "$bed" "$zus" "${EINGABE[gleich]}" durchsatz
  zeiten=()
  for _ in 1 2 3 4 5; do
    a=$(date +%s%N); "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/bau.log" 2>&1 || { echo "$name: Bau scheitert"; cat "$TMP/bau.log"; exit 1; }
    zeiten+=($(( ($(date +%s%N) - a) / 1000000 )))
  done
  sed 's/^fn lauf/@stack_limit(1)\nfn lauf/' "$TMP/p.lyx" > "$TMP/st.lyx"
  rahmen="$("$LYXC" "$TMP/st.lyx" --std-path="$ROOT" -o "$TMP/st" 2>&1 | grep -o 'belegt [0-9]* Byte' | grep -o '[0-9]*')"
  printf '%-28s %6s ms  %7s Byte  Rahmen %s\n' "$name" "$(printf '%s\n' "${zeiten[@]}" | sort -n | sed -n 3p)" "$(stat -c%s "$TMP/p")" "${rahmen:-?}"
done

for kette in durchsatz latenz; do
  for kl in gleich schwellennah gleichheit filtergleich; do
    echo; echo "== $kette, Eingaben $kl: Befehle je Entscheidung; ns je Entscheidung Median [min..max]"
    k=0
    for v in "${VARIANTEN[@]}"; do
      IFS='|' read -r name prof bed zus <<<"$v"
      prog "$TMP/p.lyx" "$prof" "$bed" "$zus" "${EINGABE[$kl]}" "$kette"
      "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/v$k" > "$TMP/bau.log" 2>&1 || { echo "$name: Bau scheitert"; exit 1; }
      : > "$TMP/t$k"; k=$((k+1))
    done
    for _ in $(seq "$LAEUFE"); do
      for ((i = 0; i < k; i++)); do
        a=$(date +%s%N); taskset -c 2 "$TMP/v$i" > "$TMP/o$i"; b=$(date +%s%N)
        echo $(( b - a )) >> "$TMP/t$i"
      done
    done
    i=0
    for v in "${VARIANTEN[@]}"; do
      name="${v%%|*}"
      ins="$(perf stat -x, -e instructions:u "$TMP/v$i" 2>&1 >/dev/null | grep instructions | cut -d, -f1)"
      sort -n "$TMP/t$i" | awk -v n="$N" -v name="$name" -v ins="${ins:-0}" -v tr="$(cat "$TMP/o$i")" \
        '{a[NR]=$1} END {printf "%-28s %6.1f Befehle  %6.2f ns [%.2f..%.2f]  Treffer %s\n", name, ins/n, a[int((NR+1)/2)]/n, a[1]/n, a[NR]/n, tr}'
      i=$((i+1))
    done
  done
done
echo; echo "Last nachher: $(cut -d' ' -f1-3 /proc/loadavg)"
