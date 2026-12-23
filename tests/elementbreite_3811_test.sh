#!/usr/bin/env bash
# tests/elementbreite_3811_test.sh -- #3811 (Vorstufe): Arrays verschiedener
# Elementbreite mischen sich nicht (Nutzerentscheidung 2026-12-23). Beide Seiten:
# die gemischten Faelle werden gemeldet, gleiche Breiten bleiben angenommen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
M='fn main(): int64 {'; E='return 0; }'
fall() { # soll(nein|ja) marke quelltext
  printf '%s\n' "$3" > "$TMP/t.lyx"
  if "$LYXC" "$TMP/t.lyx" --std-path="$ROOT" -o "$TMP/t" >"$TMP/log" 2>&1; then ist=ja
  elif grep -q '(#3811)' "$TMP/log"; then ist=nein
  else ist=anderer_fehler; fi
  if [ "$ist" = "$1" ]; then echo "PASS $2"; PASS=$((PASS+1)); else echo "FAIL $2: $ist"; FAIL=$((FAIL+1)); grep -m2 -i error "$TMP/log"; fi
}
fall nein argument "fn w(x: int64[]) {} $M var a: int8[4]; w(a); $E"
fall nein gegenrichtung "fn w(x: int8[]) {} $M var a: int64[4]; w(a); $E"
fall nein init "$M var a: int8[4]; var b: int64[] := a; $E"
fall nein zuweisung "$M var a: int8[] := [1]; var b: int64[] := [2]; b := a; $E"
fall nein rueckgabe "fn f(a: int32[]): int64[] { return a; } $M $E"
fall nein feld "type S = struct { d: int64[]; }; $M var a: int8[] := [1]; var s: S; s.d := a; $E"
fall nein alias "type B = int8; fn w(x: int64[]) {} $M var a: B[4]; w(a); $E"
fall nein methode "type C = class { fn w(x: int64[]) {} }; $M var c: C := new C(); var a: int8[4]; c.w(a); $E"
fall nein funktionswert "fn w(x: int64[]) {} $M var f: fn(int64[]): void := w; var a: int8[4]; f(a); $E"
fall nein f32_int32 "fn w(x: int32[]) {} $M var a: f32[4]; w(a); $E"
fall ja gleiche_breite "fn w(x: int8[]) {} fn u(x: uint8[]) {} $M var a: int8[4]; w(a); u(a); w([1,2]); var b: int8[] := [1]; var c: int8[] := a; $E"
fall ja acht_byte "fn w(x: int64[]) {} $M var a: int64[4]; w(a); var b: f64[] := [1.0]; $E"
fall ja nacktes_array "fn w(x: array) {} $M var a: int8[4]; w(a); $E"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
