#!/usr/bin/env bash
# tests/align_var_3823_test.sh -- #3823: @align(N) an einer Modulvariablen (x86-64)
# legt den Slot auf eine N-Grenze (vorher still verworfen); @volatile, @redundant,
# @align und @must_use gelten im @if-Block (vorher abgewiesen). Gemessen wird die
# ADRESSE, nicht das Vorhandensein.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/a.lyx" <<'LYX'
con K: int64 := 1;
var pad: int64;
@if (K == 1) {
  @align(256) var G: int64;
  @volatile var V: int64;
  @redundant var R: int64;
  @must_use fn f(): int64 { return 5; }
}
var pad2: int64;
@align(4096) var H: int64;
pub @align(64) var P: int64;
fn main(): int64 {
  var a: int64 := @G; var b: int64 := @H; var c: int64 := @P;
  G := 7; V := 3; R := 4; H := 1; P := 2;
  PrintInt(a % 256); PrintStr(" "c); PrintInt(b % 4096); PrintStr(" "c); PrintInt(c % 64); PrintStr(" "c);
  PrintInt(G + V + R + f() + H + P);
  return 0;
}
LYX
"$LYXC" "$TMP/a.lyx" -o "$TMP/a" >/dev/null 2>"$TMP/a.err" || { echo "FAIL a: uebersetzt nicht: $(grep -m1 -i error "$TMP/a.err")"; FAIL=1; }
got="$("$TMP/a" 2>&1)"
if [ "$got" = "0 0 0 22" ]; then echo "PASS Adressen und Werte"; else echo "FAIL Adressen/Werte: '$got' (erwartet '0 0 0 22')"; FAIL=1; fi
printf 'var X: int64;\n@align(48) var G: int64;\nfn main(): int64 { return 0; }\n' > "$TMP/b.lyx"
"$LYXC" "$TMP/b.lyx" -o "$TMP/b" >/dev/null 2>"$TMP/b.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "Zweierpotenz" "$TMP/b.err"; then echo "PASS krumme Ausrichtung abgewiesen"; else echo "FAIL krumme Ausrichtung: rc=$rc"; FAIL=1; fi
# Gegenprobe: was im @if-Block weiter nicht umgesetzt ist, bleibt laut.
printf '@if (1 == 1) {\n  @dal(A) fn F() {}\n}\nfn main(): int64 { return 0; }\n' > "$TMP/c.lyx"
"$LYXC" "$TMP/c.lyx" -o "$TMP/c" >/dev/null 2>"$TMP/c.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "nicht umgesetzt" "$TMP/c.err"; then echo "PASS @dal im @if-Block bleibt abgewiesen"; else echo "FAIL @dal im @if: rc=$rc"; FAIL=1; fi
exit $FAIL
