#!/usr/bin/env bash
# tests/elementbreite_3811_test.sh -- #3811: Arrays verschiedener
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
  if (cd "$TMP" && "$LYXC" t.lyx --std-path="$ROOT" -o t) >"$TMP/log" 2>&1; then ist=ja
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
fall nein ohne_typ "$M var a: int8[4]; var b := a; $E"
fall nein modul_ohne_typ "var a: int8[3]; var b := a; $M $E"
fall nein nacktes_array "fn w(x: array) {} $M var a: int8[4]; w(a); $E"
fall ja nacktes_array_int64 "fn w(x: array) {} $M var a: int64[4]; w(a); $E"
fall nein generisch "fn g<T>(x: T[]) {} $M var a: int8[4]; g<int64>(a); $E"
fall nein generisch_gleich "fn g<T>(x: T[]) {} $M var a: int8[4]; g<int8>(a); $E"
fall ja generisch_int64 "fn g<T>(x: T[]): T[] { return x; } $M var a: int64[4]; var b: int64[] := g<int64>(a); $E"
fall nein new_falsch "$M var a: int64[] := new int8[](4); $E"
fall nein f16_int16 "$M var a: f16[2]; var b: int16[] := a; $E"
fall nein f16_bf16 "$M var a: f16[2]; var b: bf16[] := a; $E"
fall ja f16_gleich "fn w(x: f16[]) {} $M var a: f16[2]; w(a); $E"
fall ja new_bool_ist_acht_byte "$M var a: int64[] := new bool[](4); $E"
fall ja new_richtig "$M var a: bool[] := new bool[](3); var b: f32[] := new f32[](2); var c: int8[] := new int8[](2); $E"
fall nein cast "$M var a: int8[4]; var b := a as int64[]; $E"
fall ja cast_adresse "$M var a: int8[4]; var p: int64 := a as int64; $E"
# Ueber die Unit-Grenze: ir_lower parst importierte Units neu, ohne die Elementtypen von sema.
# Darum darf eine Unit keine schmalen Arrays nennen (laut; Inline-Felder ausgenommen), und in eine Unit ohne sie
# geht kein schmales Array hinein.
printf 'unit um;\npub fn m(x: int64[]): int64 { return 1; }\n' > "$TMP/um.lyx"
fall nein import_param "import um; $M var a: int8[4]; m(a); $E"
fall ja import_acht_byte "import um; $M var a: int64[4]; m(a); var b: int8[4]; b[0] := 1; $E"
printf 'unit us;\npub fn o(x: int8[]): int64 { return 1; }\n' > "$TMP/us.lyx"
fall nein import_schmaler_param "import us; $M var a: int8[4]; o(a); $E"
printf 'unit ur;\npub fn z(): int64 { var a: int8[] := [1,2]; return a[1]; }\n' > "$TMP/ur.lyx"
fall nein import_schmal_im_rumpf "import ur; $M z(); $E"
printf 'unit ut;\ntype B = int16;\npub fn z(): int64 { var a: B[2]; return a[1]; }\n' > "$TMP/ut.lyx"
fall nein import_schmal_alias "import ut; $M z(); $E"
printf 'unit uf;\ntype R = struct { e: [4]int8; z: int64; };\npub fn z(): int64 { var r: R; r.e[1] := -2; return r.e[1] as int64; }\n' > "$TMP/uf.lyx"
fall ja import_inline_feld "import uf; $M if (z() != 0 - 2) { return 1; } $E"
cp "$TMP/ur.lyx" "$TMP/t.lyx"
if (cd "$TMP" && "$LYXC" --compile-unit t.lyx --std-path="$ROOT" -o t.lyu) >"$TMP/log" 2>&1; then { echo "FAIL compile_unit: nimmt ein schmales Array an"; FAIL=$((FAIL+1)); }
elif grep -q '(#3811)' "$TMP/log"; then { echo "PASS compile_unit"; PASS=$((PASS+1)); }
else { echo "FAIL compile_unit: $(tail -2 "$TMP/log")"; FAIL=$((FAIL+1)); }; fi
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
