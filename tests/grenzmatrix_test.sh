#!/usr/bin/env bash
# tests/grenzmatrix_test.sh — Grenzwertmatrix je Typ und Operator auf x86-64,
# arm64 und riscv, je -O0/-O2 (#3499). Erzeuger: tests/lib/grenz_matrix.py.
#
#   grenzmatrix_test.sh                 kurze Auswahl mit Gegenproben
#   GRENZ_LANG=1 grenzmatrix_test.sh    ganze Matrix (make test-grenzmatrix),
#                                       Zellenliste in build/grenzmatrix/zellen.tsv

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
. "$ROOT/tests/lib/differenz_menge.sh"
export LYXC
[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
gen() { python3 -I "$ROOT/tests/lib/grenz_matrix.py" "$@" || { echo "FAIL Erzeuger"; exit 1; }; }
anzahl() { grep -c "^$1"$'\t' "$2/zellen.tsv"; }

# Zellen ohne Sollwert, deren Ziele bekanntermassen verschieden rechnen:
# Gleitkomma -> Ganzzahl ausserhalb des Bereichs (NaN, Inf, zu gross), ebnf.md
# legt nichts fest. #TODO (Issue legt der Integrator an).
BEKANNT='^cast\.f(32|64)\.(int32\.(nan|inf|ueber_i64)|int64\.(nan|inf|ueber_i64)) '

# vergleich PROGRAMM... — dieselbe Ausgabe auf allen sechs Zellen? Abweichende
# Zeilen nennen die Zelle. Bekannte Abweichungen muessen abweichen.
vergleich() {
  local f z s t emu tflag name ab
  for f in "$@"; do
    name="$(basename "${f%.lyx}")"; : > "$TMP/ab"
    for z in x86 arm64 riscv; do
      tflag=""; emu=""
      case $z in
        arm64) tflag=--target=arm64; emu="$QEMU_ARM64" ;;
        riscv) tflag=--target=riscv; emu="$QEMU_RISCV64" ;;
      esac
      for s in -O0 -O2; do
        t="$TMP/$z$s"
        if ! "$LYXC" --std-path="$ROOT" $tflag $s "$f" -o "$t.bin" >"$t.log" 2>&1; then
          no "$name $z$s uebersetzt nicht: $(grep -im1 error "$t.log")"; continue 3
        fi
        (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && exec timeout 60 $emu "$t.bin" >"$t.out" 2>&1) ||
          { no "$name $z$s rc=$?"; continue 3; }
        [ "$z$s" = x86-O0 ] && { [ -s "$t.out" ] || { no "$name ohne Ausgabe"; continue 3; }; continue; }
        diff "$TMP/x86-O0.out" "$t.out" | sed -n "s/^> \(.*\)/\1 [$z$s]/p" >> "$TMP/ab"
      done
    done
    ab="$(grep -Ev "$BEKANNT" "$TMP/ab")"
    if [ -n "$ab" ]; then no "$name: Ziele weichen von x86-64 -O0 ab:"; head -20 <<<"$ab" | sed 's/^/    /'
    elif [[ $name != gleit_* ]]; then ok "$name: alle Ziele gleich"
    elif [ -s "$TMP/ab" ]; then ok "$name: gleich bis auf $(cut -d' ' -f1 "$TMP/ab" | sort -u | wc -l) bekannte Zellen (#TODO)"
    else no "$name: bekannte Abweichung besteht nicht mehr, BEKANNT streichen"; fi
  done
}

zaehlen() {
  echo "Zellen: $(anzahl soll "$1") mit Sollwert, $(anzahl vergleich "$1") nur Zielvergleich, $(anzahl fehlt "$1") nicht abgedeckt"
}

if [ "${GRENZ_LANG:-0}" = 1 ]; then
  aus="$ROOT/build/grenzmatrix"; mkdir -p "$aus"
  gen "$aus"
  menge "$aus/rot.log" "$aus"/soll/*.lyx
  vergleich "$aus"/vergleich/*.lyx
  echo "Nur Zielvergleich (ebnf.md legt nichts fest), je Gruppe:"
  awk -F'\t' '$1=="vergleich"{split($2,p,"."); n[p[1]"."p[2]]++} END{for(k in n) print "  " k " " n[k]}' "$aus/zellen.tsv" | sort
  echo "Nicht abgedeckt:"; awk -F'\t' '$1=="fehlt"{print "  " $2 ": " $3}' "$aus/zellen.tsv"
  zaehlen "$aus"
else
  g="$TMP/g"; gen "$g" --klein
  s="$g/soll"
  menge "$TMP/rot.log" "$s/op_int8.lyx" "$s/cast_int8.lyx" "$s/mod_null_uint64.lyx" "$s/div_null_int8_rtc.lyx" \
    "$s/feld_dyn4_int64_gueltig_rtc.lyx" "$s/feld_fest4_int64_lesen_laenge_rtc.lyx"
  vergleich "$g/vergleich/gleit_f64.lyx"
  zaehlen "$g"

  # Gegenprobe 1: ein verfaelschter Sollwert wird genau an seiner Zelle rot.
  GRENZ_FALSCH=int8.add.1.1 gen "$TMP/f" --klein
  aus="$(bash "$ROOT/tests/differenz_test.sh" "$TMP/f/soll/op_int8.lyx" 2>&1)"
  if grep -q '> int8\.add\.1\.1 2 2' <<<"$aus" && grep -q '< int8\.add\.1\.1 3 2' <<<"$aus" &&
     [ "$(diff "$s/op_int8.expected" "$TMP/f/soll/op_int8.expected" | grep -c '^>')" = 1 ]; then
    ok "Gegenprobe: falscher Sollwert nennt die Zelle"
  else no "Gegenprobe Sollwert: $aus"; fi
  # Gegenprobe 2: eine Zelle ohne Sollwert erhoeht die Zaehlung um genau eins.
  GRENZ_OHNE=int8.add.1.1 gen "$TMP/o" --klein
  if [ "$(anzahl vergleich "$TMP/o")" = $(($(anzahl vergleich "$g") + 1)) ] &&
     [ "$(anzahl soll "$TMP/o")" = $(($(anzahl soll "$g") - 1)) ]; then
    ok "Gegenprobe: fehlender Sollwert wird gezaehlt"
  else no "Gegenprobe Zaehlung"; fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
