#!/usr/bin/env bash
# tests/sema_intbereich_3399_test.sh — #3399 (Konstante ausserhalb des
# Typbereichs) und #3405 Punkt 1 (verlustbehaftete implizite Verengung).
#
# Vorher: `var b: uint8 := 300;` uebersetzte still und lieferte 44
# (300 mod 256); `var b: int8 := a;` mit a: int64 blieb stumm. _checkRangeAssign
# kannte nur DEKLARIERTE Bereichstypen, nie die Breite der eingebauten Typen.
#
# Entscheidung: WARNUNG statt Fehler. docs/ebnf.md (Schmale Ganzzahltypen, Breite,
# #1151) legt fest, dass ein nicht passender konstanter Wert gekuerzt wird;
# tests/int_width_test.sh pinnt `uint8 := 300` -> 44. Die Kuerzung bleibt also
# bitgleich -- neu ist nur, dass sie gemeldet wird. Hier wird deshalb BEIDES
# gemessen: die Meldung UND der unveraenderte Wert. Bitmuster (`int8 := 0xFF`,
# `uint32 := 0 - 1`) und die Grenzen selbst melden nicht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
M='fn main(): int64 { return 0; }'

# Muss uebersetzen; $3 = erwarteter Exitcode des Programms; $4 = 3399 | 3405 | still
laeuft() {
  printf '%s\n' "$2" > "$TMP/l.lyx"; rm -f "$TMP/l"
  m="$("$LYXC" --std-path="$ROOT" "$TMP/l.lyx" -o "$TMP/l" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] || [ ! -x "$TMP/l" ]; then no "$1" "uebersetzt nicht: $(printf '%s' "$m" | grep -a error | head -2)"; return; fi
  "$TMP/l"; r=$?
  if [ "$r" -ne "$3" ]; then no "$1" "Exitcode $r statt $3"; return; fi
  case "$4" in
    still)  case "$m" in *"#3399"*|*"#3405"*) no "$1" "meldet, obwohl es passt: $(printf '%s' "$m" | grep -a '#33')" ;; *) ok "$1" ;; esac ;;
    3399)   case "$m" in *"#3399"*) ok "$1" ;; *) no "$1" "keine #3399-Meldung" ;; esac ;;
    3405)   case "$m" in *"#3405"*) ok "$1" ;; *) no "$1" "keine #3405-Meldung" ;; esac ;;
  esac
}
# Eine Konstante ausserhalb der Breite: WARNUNG (docs/ebnf.md legt die Kuerzung fest,
# tests/int_width_test.sh pinnt sie) -- gemessen wird beides: die Meldung UND
# der unveraenderte, gekuerzte Wert. $3 = Wert, den die Kuerzung liefert.
kuerzt() {
  laeuft "$1" "$2
fn main(): int64 { return F() + 100; }" $(( $3 + 100 )) 3399
}
M='fn main(): int64 { return 0; }'

# --- #3399: ausserhalb der Breite meldet, kuerzt bitgleich weiter ----------------
kuerzt "Repro: uint8 := 300 (liefert weiter 44)" "fn F(): int64 { var b: uint8 := 300; return b; }" 44
kuerzt "uint8 := 256" "fn F(): int64 { var b: uint8 := 256; return b; }" 0
kuerzt "int8 := -129" "fn F(): int64 { var b: int8 := 0 - 129; return b; }" 127
kuerzt "int8 := 256" "fn F(): int64 { var b: int8 := 256; return b; }" 0
kuerzt "int16 := 65536" "fn F(): int64 { var b: int16 := 65536; return b; }" 0
kuerzt "uint16 := 65536" "fn F(): int64 { var b: uint16 := 65536; return b; }" 0
kuerzt "int32 := 4294967296" "fn F(): int64 { var b: int32 := 4294967296; return b; }" 0
kuerzt "uint32 := 4294967296" "fn F(): int64 { var b: uint32 := 4294967296; return b; }" 0
kuerzt "Zuweisung: g := 256" "fn F(): int64 { var g: uint8 := 7; g := 256; return g; }" 0
kuerzt "Rueckgabe uint8: return 300" "fn F(): uint8 { return 300; }" 44
kuerzt "Parameter: P(300)" "fn P(x: uint8): int64 { return x; }
fn F(): int64 { return P(300); }" 44
kuerzt "con-Ausdruck: 100 + 200" "fn F(): int64 { var z: uint8 := 100 + 200; return z; }" 44
kuerzt "con-Bezeichner" "con LIM: int64 := 300;
fn F(): int64 { var h: uint8 := LIM; return h; }" 44
kuerzt "Modulvariable" "var gv: uint8 := 300;
fn F(): int64 { return gv; }" 44
kuerzt "Strukturfeld: s.f := 300" "type S = struct { f: uint8; g: int8; };
fn F(): int64 { var s: S; s.f := 300; return s.f; }" 44

# --- #3399, still: Grenzen und Bitmuster, Wert unveraendert -----------------------
laeuft "Grenzen aller Breiten, Werte stimmen, keine Meldung" "fn main(): int64 {
  var a: uint8 := 255;  var b: uint8 := 0;
  var c: int8 := 0 - 128;  var d: int8 := 127;
  var e: int16 := 0 - 32768;  var f: int16 := 32767;
  var g: uint16 := 65535;
  var h: int32 := 0 - 2147483648;  var i: int32 := 2147483647;
  var j: uint32 := 4294967295;
  var k: uint8 := 0;  k := 255;
  if (a != 255 || b != 0) { return 1; }
  if (c != 0 - 128 || d != 127) { return 2; }
  if (e != 0 - 32768 || f != 32767) { return 3; }
  if (g != 65535) { return 4; }
  if (h != 0 - 2147483648 || i != 2147483647) { return 5; }
  if (j != 4294967295) { return 6; }
  if (k != 255) { return 7; }
  return 42;
}" 42 still
laeuft "Bitmuster int8 := 0xFF: keine Meldung, Wert -1" "fn main(): int64 {
  var f: int8 := 0xFF;
  return f + 43;
}" 42 still
laeuft "Bitmuster int8 := 130 (-126) und int32 := 4294967295: keine Meldung" "fn main(): int64 {
  var a: int8 := 130;  var b: int32 := 4294967295;
  if (a != 0 - 126 || b != 0 - 1) { return 1; }
  return 42;
}" 42 still
laeuft "Bitmuster uint32 := 0 - 1: keine Meldung, Wert 4294967295" "fn main(): int64 {
  var q: uint32 := 0 - 1;
  if (q != 4294967295) { return 1; }
  return 42;
}" 42 still

# --- #3405 Punkt 1: Verengung ----------------------------------------------------
laeuft "Verengung int64 -> int8 ohne as: Hinweis, Wert wird gekuerzt" "fn Narrow(a: int64): int64 { var b: int8 := a; return b; }
fn main(): int64 { return Narrow(300); }" 44 3405
laeuft "mit \`as\` schweigt es" "fn Narrow(a: int64): int64 { var b: int8 := a as int8; return b; }
fn main(): int64 { return Narrow(300); }" 44 still
laeuft "Verbreiterung int8 -> int64 schweigt" "fn W(a: int8): int64 { var b: int64 := a; return b; }
fn main(): int64 { var s: int8 := 42; return W(s); }" 42 still
laeuft "gleiche Breite (int32 := int32) schweigt" "fn W(a: int32): int64 { var b: int32 := a; return b; }
fn main(): int64 { return W(42); }" 42 still
laeuft "Literal in schmalen Typ schweigt (ein Literal ist keine Verengung)" "fn main(): int64 { var b: int8 := 42; return b; }" 42 still
laeuft "Rueckgabe int64 -> int32 ohne as: Hinweis" "fn R(a: int64): int32 { return a; }
fn main(): int64 { return R(42); }" 42 3405
laeuft "Argument int64 -> uint8 ohne as: Hinweis" "fn P(x: uint8): int64 { return x; }
fn Q(a: int64): int64 { return P(a); }
fn main(): int64 { return Q(42); }" 42 3405

echo "== $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
