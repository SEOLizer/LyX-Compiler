#!/usr/bin/env bash
# tests/num_regeln_3651_test.sh — #3651: in num-Funktionen nur gerade Ausdruecke
# aus + - * / und gepruefte Wandlungen. Je verbotenem Konstrukt NUM006, daneben
# die Positivfaelle (kein NUM006/NUM004). Importierter Bereichstyp: NUM004.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

lauf() { printf '%s\n' "$1" > "$TMP/f.lyx"; rm -f "$TMP/f.out"
  timeout 60 "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/f.out" > "$TMP/log" 2>&1; RC=$?; }

H='type Raw = int64 range -1000..1000;
fn h(): int64 { return 1; }
var g: int64 := 3;
con KK: int64 := 3;
@accuracy(abs: 0.000001)
@numeric(mode: precision, bits: 53)'
M='fn main(): int64 { return 0; }'
fnq() { printf '%s\nfn d(raw: Raw): f64 { %s }\n%s' "$H" "$1" "$M"; }

# nein <name> <rumpf>: NUM006, kein Erzeugnis
nein() { lauf "$(fnq "$2")"
  if [ $RC -ne 0 ] && [ $RC -lt 124 ] && [ ! -e "$TMP/f.out" ] && grep -qF NUM006 "$TMP/log"; then ok "$1"; else no "$1" "rc=$RC $(head -3 "$TMP/log")"; fi; }
# ja <name> <quelle>: die Regelpruefung laesst es durch
ja() { lauf "$2"
  if grep -qE 'NUM00(1|4|6)' "$TMP/log"; then no "$1" "$(grep -m1 NUM "$TMP/log")"; return; fi
  if [ $RC -eq 0 ] || grep -qF NUM005 "$TMP/log"; then ok "$1"; else no "$1" "rc=$RC $(head -3 "$TMP/log")"; fi; }

X='var x: num := raw as num;'
ja "Referenzfunktion"   "$(fnq "$X var t: num := 10; return (x / t) as f64;")"
ja "alle Operatoren"    "$(fnq "$X var y: num := -x * 2 + 1.5 - x / 4; y := y + 1; return (y) as f64;")"
ja "int32-Parameter"    "$H"$'\n'"fn d(raw: int32): f64 { var x: num := raw as num; return x as f64; }"$'\n'"$M"
ja "ungenutzter f64-Parameter" "$H"$'\n'"fn d(q: f64): f64 { var x: num := 1; return x as f64; }"$'\n'"$M"

nein "Vergleich"        "$X var y: num := x < 1; return y as f64;"
nein "Verzweigung"      "$X if (1 == 1) { x := 1; } return x as f64;"
nein "Schleife"         "$X while (false) { } return x as f64;"
nein "for"              "$X for i := 0 to 3 { } return x as f64;"
nein "Aufruf"           "$X var y: num := h(); return y as f64;"
nein "Rekursion"        "$X var y: num := d(raw); return y as f64;"
nein "I/O"              "$X PrintInt(1); return x as f64;"
nein "globaler Zustand" "$X var y: num := g; return y as f64;"
nein "Konstante"        "$X var y: num := KK; return y as f64;"
nein "Modulo"           "$X var y: num := x % 2; return y as f64;"
nein "fremde Variable"  "$X var k: int64 := 1; return x as f64;"
nein "Parameter ohne as" "var x: num := raw; return x as f64;"
nein "Cast nach int64"  "$X var y: num := x as int64; return y as f64;"
nein "Zuweisung an Parameter" "$X raw := 1; return x as f64;"
nein "Rueckgabe ohne as f64" "$X return x;"
nein "frueher return"   "$X return x as f64; x := 1; return x as f64;"
nein "ohne return"      "$X x := 1;"
nein "ohne Startwert"   "var x: num; return x as f64;"
nein "volatile"         "@volatile var x: num := raw as num; return x as f64;"
nein "Zufall/Uhr"       "$X var y: num := Random(); return y as f64;"
lauf "$H"$'\n'"fn d(raw: Raw): int64 { var x: num := raw as num; return x as f64; }"$'\n'"$M"
grep -qF NUM006 "$TMP/log" && ok "Rueckgabetyp nicht f64" || no "Rueckgabetyp nicht f64" "$(head -3 "$TMP/log")"

# Parameterliste: sema sieht diese Funktionen nicht.
for q in "q: Blah" "raw: Raw" "q: pchar"; do
  lauf "$H"$'\n'"fn d(raw: Raw, $q): f64 { var x: num := raw as num; return x as f64; }"$'\n'"$M"
  [ $RC -ne 0 ] && [ ! -e "$TMP/f.out" ] && grep -qF NUM006 "$TMP/log" && ok "Parameter $q" || no "Parameter $q" "rc=$RC"
done

# Eingabebereich.
bereich() { lauf "$2"; grep -qF NUM004 "$TMP/log" && [ $RC -ne 0 ] && ok "$1" || no "$1" "$(head -3 "$TMP/log")"; }
F='fn d(raw: T): f64 { var x: num := raw as num; return x as f64; }'
printf 'unit nr;\npub type Fern = int64 range 0..10;\n' > "$TMP/nr.lyx"
bereich "importierter Bereichstyp" "import nr;"$'\n'"$H"$'\n'"${F/T/Fern}"$'\n'"$M"
bereich "f64-Parameter genutzt"    "$H"$'\n'"${F/T/f64}"$'\n'"$M"
bereich "f32-Parameter genutzt"    "$H"$'\n'"${F/T/f32}"$'\n'"$M"
bereich "wraps-Typ" "type W = int64 wraps 0..10;"$'\n'"$H"$'\n'"${F/T/W}"$'\n'"$M"
lauf "type Raw = int64 range 0..1;"$'\n'"@numeric(mode: precision, bits: 53)"$'\n'"fn d(raw: Raw): f64 { var x: num := raw as num; return x as f64; }"$'\n'"$M"
grep -qF "NUM004" "$TMP/log" && ok "ohne @accuracy" || no "ohne @accuracy" "$(head -3 "$TMP/log")"

# Ausserhalb der freien Funktion der obersten Ebene.
lauf "type K = class { fn m(): f64 { var x: num := 1; return x as f64; } };"$'\n'"$M"
[ $RC -ne 0 ] && grep -qE 'NUM00(1|5)' "$TMP/log" && ok "Methode" || no "Methode" "$(head -3 "$TMP/log")"
lauf "@numeric(mode: precision, bits: 53);"$'\n'"type K = class { fn m(): f64 { var x: num := 1; return x as f64; } };"$'\n'"$M"
[ $RC -ne 0 ] && grep -qF NUM005 "$TMP/log" && ok "Methode mit Unit-Profil" || no "Methode mit Unit-Profil" "rc=$RC $(head -3 "$TMP/log")"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
