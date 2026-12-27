#!/usr/bin/env bash
# tests/energy_eine_funktion_4135_test.sh -- #4135: `@energy(N)` ohne `;` gilt
# nur fuer die folgende Funktion. Gemessen am Erzeugnis (Entrollgrad).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
B='fn %s(n: int64): int64 { var a: [64]int64; var s: int64 := 0; for i := 0 to 63 do { a[i] := i + n; } for j := 0 to 63 do { s := s + a[j]; } return s; }'
F=$(printf "$B" f); G=$(printf "$B" g); M='fn main(): int64 { PrintInt(f(1) + g(2)); return 0; }'
bau() { printf '%s\n' "$2" > $1.lyx; timeout 120 "$LYXC" --std-path="$ROOT" $1.lyx -o $1 > $1.log 2>&1 || { nok "$1: $(grep -a error $1.log | head -3)"; return 1; }
  [ "$(timeout 10 ./$1)" = 4224 ] || nok "$1: falsches Ergebnis"; }
bau nur_f   "@energy(1)"$'\n'"$F"$'\n'"$G"$'\n'"$M"
bau f1_g3   "@energy(1);"$'\n'"$F"$'\n'"@energy(3);"$'\n'"$G"$'\n'"$M"
bau beide_1 "@energy(1);"$'\n'"$F"$'\n'"$G"$'\n'"$M"
cmp -s nur_f f1_g3   && ok nur_die_folgende || nok nur_die_folgende
cmp -s nur_f beide_1 && nok stufe_sichtbar  || ok stufe_sichtbar   # die Messung unterscheidet die Stufen
# Eine Kette aus Direktiven bleibt eine Folge von Anweisungen.
bau kette "@energy(1)"$'\n'"@overflow_check(true)"$'\n'"$F"$'\n'"$G"$'\n'"$M" && ok direktiven_kette
exit $FAIL
