#!/usr/bin/env bash
# tests/x86_vnni_3296_test.sh -- int8-Skalarprodukt ueber VPDPBUSD (#3296):
# AVX-VNNI (VEX, --target-cpu=avxvnni) und AVX-512 VNNI (EVEX, avx512vnni).
set -u
. "$(dirname "$0")/lib/x86_hw.sh"
VEX="c4e26550c4"      # vpdpbusd ymm0,ymm3,ymm4
EVEX="62f2654850c4"   # vpdpbusd zmm0,zmm3,zmm4

cat > "$TMP/w.lyx" <<'LYX'
unit main;
import std.io;
import std.alloc;
import std.cpu.features;
import std.nn_int8;

var saat: int64 := 7;
fn zufall(): int64 { saat := (saat * 1103515245 + 12345) & 0x7FFFFFFF; return (saat >> 16) & 255; }
fn s8(x: int64): int64 { x := x & 255; if (x > 127) { return x - 256; } return x; }
fn ref(a: int64, b: int64, n: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + s8(peek8(a + i)) * s8(peek8(b + i)); i := i + 1; }
  return s;
}

fn main(): int64 {
  var da: int64 := 0;
  if (TARGET_HAS_AVX512VNNI != 0 && CpuHasAVX512VNNI() != 0) { da := 1; }
  if (TARGET_HAS_AVXVNNI != 0 && CpuHasAVXVNNI() != 0) { da := 1; }
  if (da == 0) { PrintStrLn("KEIN-MERKMAL vnni"); }
  var max: int64 := 1048653;      // mehr als zwei 8192er-Blockstuecke
  var a: int64 := alloc(max); var b: int64 := alloc(max);
  var schlecht: int64 := 0; var faelle: int64 := 0;
  var muster: int64 := 0;
  while (muster < 6) {
    var i: int64 := 0;
    while (i < max) {
      var x: int64 := zufall(); var y: int64 := zufall();
      if (muster == 1) { x := 128; y := 128; }   // -128 * -128
      if (muster == 2) { x := 128; y := 127; }
      if (muster == 3) { x := 127; y := 128; }
      if (muster == 4) { x := 127; y := 127; }
      poke8(a + i, x); poke8(b + i, y);
      i := i + 1;
    }
    var n: int64 := 0;
    while (n <= 300) {
      if (NnDotS8(a + (n % 3), b, n) != ref(a + (n % 3), b, n)) { schlecht := schlecht + 1; }
      faelle := faelle + 1; n := n + 1;
    }
    if (NnDotS8(a, b, max) != ref(a, b, max)) { schlecht := schlecht + 1; }
    faelle := faelle + 1;
    muster := muster + 1;
  }
  PrintStr("faelle="); PrintLn(faelle);
  PrintStr("abweichungen="); PrintLn(schlecht);
  return 0;
}
LYX
cat > "$TMP/d.lyx" <<'LYX'
import std.alloc;
fn main(): int64 { var p: int64 := alloc(64); return dot_s8_vnni256(p, p, 1); }
LYX
cat > "$TMP/e.lyx" <<'LYX'
import std.alloc;
fn main(): int64 { var p: int64 := alloc(64); return dot_s8_vnni512(p, p, 1); }
LYX

baue "$TMP/w.lyx" "$TMP/ohne" || { ende; exit 1; }
baue "$TMP/w.lyx" "$TMP/vex"  --target-cpu=avxvnni    || { ende; exit 1; }
baue "$TMP/w.lyx" "$TMP/evex" --target-cpu=avx512vnni || { ende; exit 1; }
hat      "$TMP/vex"  "VEX-VPDPBUSD"  "$VEX"
hat      "$TMP/evex" "EVEX-VPDPBUSD" "$EVEX"
hatnicht "$TMP/ohne" "VEX-VPDPBUSD"  "$VEX"
hatnicht "$TMP/ohne" "EVEX-VPDPBUSD" "$EVEX"
hatnicht "$TMP/vex"  "EVEX-VPDPBUSD" "$EVEX"
hatnicht "$TMP/evex" "VEX-VPDPBUSD"  "$VEX"
baue "$TMP/d.lyx" "$TMP/d1" && bricht_ab "$TMP/d1" dot_s8_vnni256
baue "$TMP/e.lyx" "$TMP/e1" && bricht_ab "$TMP/e1" dot_s8_vnni512
wert "$TMP/vex"  avxvnni    "^abweichungen=0$"
wert "$TMP/evex" avx512vnni "^abweichungen=0$"
ende
