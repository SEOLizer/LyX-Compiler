#!/usr/bin/env bash
# tests/overflow_check_breiten_3211_2889_test.sh — @overflow_check je Breite und
# Operation (#2889), auch bei Konstanten und eingebetteten Aufrufen (#3211).
#
# `jno` allein sah nur den vorzeichenbehafteten 64-Bit-Fall: `u64max + 1` lief
# still auf 0, `i64max + 1` in uint64 brach faelschlich ab, `u8 250+10` und
# `i8 127+1` kamen gekuerzt durch. Und eine gefaltete Konstante kam gar nicht
# erst bis zu einer Pruefung.
#
# Geprueft werden BEIDE Seiten: der groesste gueltige Wert muss richtig
# herauskommen, der erste ungueltige muss abbrechen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

build() { # dekl, rumpf
  printf '@overflow_check(true);\nimport std.io;\n%s\nfn main(): int64 {\n%s\n  return 0;\n}\n' "$1" "$2" > "$TMP/c.lyx"
  rm -f "$TMP/c"
  (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c") >"$TMP/c.log" 2>&1
}
gut() { # name, dekl, rumpf, erwartet
  build "$2" "$3" || { no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return; }
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?
  if [ $rc -eq 0 ] && [ "$got" = "$4" ]; then ok "$1"; else no "$1" "rc=$rc '$got' statt '$4'"; fi
}
bricht() { # name, dekl, rumpf
  build "$2" "$3" || { no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return; }
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && echo "$got" | grep -q 'overflow'; then ok "$1"; else no "$1" "kein Abbruch, rc=$rc '$got'"; fi
}

# --- int64 und uint64 ---------------------------------------------------
I='var a: int64 := 9223372036854775806; var b: int64 := 1;'
gut    i64_add_gut    "" "$I PrintLn(a + b);" 9223372036854775807
bricht i64_add_ueber  "" "$I PrintLn(a + b + b);"
bricht i64_mul_ueber  "" "$I PrintLn(a * 2);"
bricht i64_sub_ueber  "" "var a: int64 := -9223372036854775807; var b: int64 := 2; PrintLn(a - b);"
gut    u64_add_gut    "" "var a: uint64 := 9223372036854775807; var b: uint64 := a + 1; if (b == 0x8000000000000000) { PrintLn(1); }" 1
bricht u64_add_ueber  "" "var a: uint64 := 0xFFFFFFFFFFFFFFFF; var b: uint64 := a + 1; PrintLn(b);"
bricht u64_add_var    "" "var a: uint64 := 0xFFFFFFFFFFFFFFFF; var c: uint64 := 1; var b: uint64 := a + c; PrintLn(b);"
gut    u64_sub_gut    "" "var a: uint64 := 0x8000000000000000; var b: uint64 := a - 1; if (b == 0x7FFFFFFFFFFFFFFF) { PrintLn(1); }" 1
bricht u64_sub_ueber  "" "var a: uint64 := 1; var b: uint64 := a - 2; PrintLn(b);"
gut    u64_mul_gut    "" "var a: uint64 := 0x4000000000000000; var b: uint64 := a * 2; if (b == 0x8000000000000000) { PrintLn(1); }" 1
bricht u64_mul_ueber  "" "var a: uint64 := 0x8000000000000000; var b: uint64 := a * 2; PrintLn(b);"
bricht u64_mul_var    "" "var a: uint64 := 0x100000000; var c: uint64 := a; var b: uint64 := a * c; PrintLn(b);"
bricht u64_param      "fn f(a: uint64, c: uint64): uint64 { var r: uint64 := a + c; return r; }" "var x: uint64 := f(0xFFFFFFFFFFFFFFFF, 1); PrintLn(x);"
bricht u64_feld       "type S = struct { v: uint64; };" "var s: S; s.v := 0xFFFFFFFFFFFFFFFF; s.v := s.v + 1; PrintLn(1);"

# --- schmale Breiten: Ueberlauf am Speicherpunkt ------------------------
for t in "u8 255" "u16 65535" "u32 4294967295" "i8 127" "i16 32767" "i32 2147483647"; do
  set -- $t
  gut    "$1_add_gut"    "" "var a: $1 := $(($2 - 1)); var b: $1 := a + 1; PrintLn(b as int64);" "$2"
  bricht "$1_add_ueber"  "" "var a: $1 := $2; var b: $1 := a + 1; PrintLn(b as int64);"
  bricht "$1_zuweisung"  "" "var a: $1 := $2; a := a + 1; PrintLn(a as int64);"
  bricht "$1_mul_ueber"  "" "var a: $1 := $2; var b: $1 := a * 2; PrintLn(b as int64);"
done
bricht u8_sub_ueber   "" "var a: u8 := 0; var b: u8 := a - 1; PrintLn(b as int64);"
bricht i8_sub_ueber   "" "var a: i8 := -128; var b: i8 := a - 1; PrintLn(b as int64);"
bricht u8_rueckgabe   "fn f(a: u8): u8 { return a + 1; }" "var x: int64 := f(255) as int64; PrintLn(x);"
# #4088: die implizite Verengung, vor der #3405 warnt, bricht ab; `as` schneidet ab.
bricht u8_implizite_verengung "" "var w: int64 := 300; var b: u8 := w; PrintLn(b as int64);"
gut    u8_as_ist_kein_ueberlauf "" "var w: int64 := 300; var b: u8 := w as u8; PrintLn(b as int64);" 44
bricht int8_minus_min    "" "var a: i8 := -128; var b: i8 := 0; b := -a; PrintLn(b as int64);"
bricht int64_minus_min   "" "var a: int64 := 0x8000000000000000; PrintLn(-a);"
gut    minus_literal_min "" "var a: int64 := -9223372036854775808; PrintLn(a);" -9223372036854775808

# --- andere Speicherorte ------------------------------------------------
bricht u64_compound   "" "var a: uint64 := 0xFFFFFFFFFFFFFFFF; a += 1; PrintLn(a);"
bricht u8_compound    "" "var a: u8 := 255; a += 1; PrintLn(a as int64);"
bricht u8_inkrement   "" "var a: u8 := 255; a++; PrintLn(a as int64);"
bricht i64_inkrement  "" "var a: int64 := 9223372036854775807; a++; PrintLn(a);"
bricht u64_global     "var g: uint64 := 0xFFFFFFFFFFFFFFFF;" "g := g + 1; PrintLn(g);"
bricht u8_global      "var g: u8 := 255;" "g := g + 1; PrintLn(g as int64);"
bricht u8_feld        "type S = struct { v: u8; };" "var s: S; s.v := 255; s.v := s.v + 1; PrintLn(s.v as int64);"
bricht u8_array       "" "var a: [2]u8; a[0] := 255; a[0] := a[0] + 1; PrintLn(a[0] as int64);"
bricht u64_array      "" "var a: [2]uint64; a[0] := 0xFFFFFFFFFFFFFFFF; a[1] := a[0] + 1; PrintLn(a[1]);"
gut    u64_schleife   "" "var s: uint64 := 0x7FFFFFFFFFFFFFF0; var i: int64 := 0; while (i < 32) { s := s + 1; i := i + 1; } if (s == 0x8000000000000010) { PrintLn(1); }" 1

# --- Konstanten und eingebettete Aufrufe (#3211) ------------------------
bricht konst_add      "" "PrintLn(9223372036854775807 + 1);"
bricht konst_mul      "" "PrintLn(9223372036854775807 * 2);"
bricht konst_eingebettet "fn f(a: int64, b: int64): int64 { return a * b; }" "PrintLn(f(9223372036854775807, 2));"
bricht konst_con      "con M: int64 := 9223372036854775807;" "PrintLn(M + 1);"
gut    konst_gut      "" "PrintLn(9223372036854775806 + 1);" 9223372036854775807
gut    konst_min_gut  "" "PrintLn(-9223372036854775807 - 1);" -9223372036854775808

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
