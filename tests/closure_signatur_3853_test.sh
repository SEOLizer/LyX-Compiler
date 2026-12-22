#!/usr/bin/env bash
# tests/closure_signatur_3853_test.sh -- #3853: die Signatur eines closure(...)-Werts wird
# gegen den erwarteten Typ geprueft (Stelligkeit, Parameter-, Rueckgabetyp) bei Argument,
# Initialisierung und Zuweisung. Davor uebersetzte `Zwei(f)` mit f: closure(int64): int64
# gegen closure(int64,int64): int64 und lieferte einen Wert aus dem Register.
# Beide Seiten: die falschen Formen werden abgewiesen, die passenden (Lambda, benannte
# Funktion, getypte und ungetypte Variable, void) laufen und rechnen richtig.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ablehnen() { # name, rumpf, erwartete Meldung
  printf 'fn Zwei(g: closure(int64, int64): int64): int64 { return g(1, 2); }\nfn Eins(g: closure(int64): int64): int64 { return g(1); }\nfn Leer(g: closure(int64)): int64 { g(1); return 0; }\nfn einsb(x: int64): int64 { return x; }\nfn leerf(x: int64) { }\nfn main(): int64 {\n  var k: int64 := 5;\n  var f: closure(int64): int64 := fn(x: int64): int64 { return x + k; };\n%s\n  return 0;\n}\n' "$2" > "$TMP/n.lyx"
  out="$(cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && echo "$out" | grep -q "$3"; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: rc=$rc ($3 erwartet)"; FAIL=$((FAIL+1)); fi
}
ablehnen stelligkeit_arg      '  var r: int64 := Zwei(f);' 'Stelligkeit'
ablehnen stelligkeit_lambda   '  var r: int64 := Zwei(fn(x: int64): int64 { return x; });' 'Stelligkeit'
ablehnen stelligkeit_init     '  var h: closure(int64): int64 := fn(x: int64, y: int64): int64 { return x + y; };' 'Stelligkeit'
ablehnen stelligkeit_zuw      '  f := fn(x: int64, y: int64): int64 { return x + y; };' 'Stelligkeit'
ablehnen parametertyp_arg     '  var r: int64 := Eins(fn(x: bool): int64 { return 1; });' 'Parametertyp'
ablehnen rueckgabetyp_funktion '  var r: int64 := Eins(leerf);' 'Rueckgabe'
ablehnen ohne_rueckgabe_erwartet '  var r: int64 := Leer(einsb);' 'Rueckgabe'

cat > "$TMP/p.lyx" <<'LYX'
import std.io;
fn Zwei(g: closure(int64, int64): int64): int64 { return g(1, 2); }
fn Eins(g: closure(int64): int64): int64 { return g(10); }
fn Leer(g: closure(int64)): int64 { g(1); return 7; }
fn dbl(x: int64): int64 { return x * 2; }
fn summe(a: int64, b: int64): int64 { return a + b; }
fn nichts(x: int64) { }
fn main(): int64 {
  var k: int64 := 5;
  var f: closure(int64): int64 := fn(x: int64): int64 { return x + k; };
  var u := fn(x: int64): int64 { return x * 3; };
  var s: closure(int64, int64): int64 := summe;
  var r: int64 := Eins(f) * 1000000 + Eins(u) * 10000 + Eins(dbl) * 100 + Zwei(s);
  r := r + Zwei(fn(a: int64, b: int64): int64 { return a * b; }) * 100000000;
  f := dbl;
  r := r + Eins(f) * 1000000000;
  if (Leer(nichts) != 7) { return 1; }
  PrintInt(r); PrintLn("");
  return 0;
}
LYX
out="$(cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" 2>&1 >/dev/null | grep -i "error")"
# Sollwert: Eins(f)=15, Eins(u)=30, Eins(dbl)=20, Zwei(s)=3 -> 15000000+300000+2000+3 ; + 2*1e8 ; + 20*1e9
SOLL=$((15*1000000 + 30*10000 + 20*100 + 3 + 2*100000000 + 20*1000000000))
IST="$("$TMP/p" 2>/dev/null)"
if [ "$IST" = "$SOLL" ]; then echo "PASS passende_formen_rechnen ($IST)"; PASS=$((PASS+1)); else echo "FAIL passende_formen_rechnen: '$IST' erwartet $SOLL $out"; FAIL=$((FAIL+1)); fi
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
