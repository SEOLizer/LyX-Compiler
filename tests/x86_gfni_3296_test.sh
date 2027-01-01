#!/usr/bin/env bash
# tests/x86_gfni_3296_test.sh -- AES-S-Box und GF(2^8) ueber GFNI (#3296),
# Zusage --target-cpu=gfni. Alle 256 S-Box-Eingaben, alle 65536 Produkte,
# AES-Bekanntwerte aus FIPS-197 ueber GFNI- und Tabellenweg.
set -u
. "$(dirname "$0")/lib/x86_hw.sh"
SBOX="660f3acfc163"    # gf2p8affineinvqb $0x63,xmm1,xmm0
INV="660f3acec105"     # gf2p8affineqb $0x5,xmm1,xmm0
MUL="660f38cfc1"       # gf2p8mulb xmm1,xmm0

cat > "$TMP/w.lyx" <<'LYX'
unit main;
import std.io;
import std.alloc;
import std.cpu.features;
import std.crypto.aes;
import std.crypto.aescore;

var saat: int64 := 3;
fn zufall(): int64 { saat := (saat * 1103515245 + 12345) & 0x7FFFFFFF; return (saat >> 16) & 255; }

fn main(): int64 {
  var da: int64 := 0;
  if (TARGET_HAS_GFNI != 0 && CpuHasGFNI() != 0) { da := 1; }
  if (da == 0) { PrintStrLn("KEIN-MERKMAL gfni"); }
  var schlecht: int64 := 0;
  var sb: int64 := alloc(256); var isb: int64 := alloc(256); var mt: int64 := alloc(65536);
  AesGfniSetzen(0);
  var a: int64 := 0;
  while (a < 256) {
    poke8(sb + a, SubByte(a)); poke8(isb + a, InvSubByte(a));
    var b: int64 := 0;
    while (b < 256) { poke8(mt + a * 256 + b, GF_mul(a, b)); b := b + 1; }
    a := a + 1;
  }
  AesGfniSetzen(1);
  if (AesGfniAktiv() != da) { schlecht := schlecht + 1; PrintStrLn("WEICHE"); }
  a := 0;
  while (a < 256) {
    if (SubByte(a) != peek8(sb + a)) { schlecht := schlecht + 1; }
    if (InvSubByte(a) != peek8(isb + a)) { schlecht := schlecht + 1; }
    var b: int64 := 0;
    while (b < 256) { if (GF_mul(a, b) != peek8(mt + a * 256 + b)) { schlecht := schlecht + 1; } b := b + 1; }
    a := a + 1;
  }
  // Alle acht Bahnen der Builtins, jede mit eigenem Wert.
  if (da != 0) {
    a := 0;
    while (a < 256) {
      var x: int64 := 0; var y: int64 := 0; var k: int64 := 0;
      while (k < 8) { x := x | (((a + k * 37) & 255) << (k * 8)); y := y | (((a * 3 + k) & 255) << (k * 8)); k := k + 1; }
      var s: int64 := gfni_sbox64(x); var t: int64 := gfni_inv_sbox64(x); var m: int64 := gfni_mul64(x, y);
      k := 0;
      while (k < 8) {
        var xk: int64 := (x >> (k * 8)) & 255; var yk: int64 := (y >> (k * 8)) & 255;
        if (((s >> (k * 8)) & 255) != peek8(sb + xk)) { schlecht := schlecht + 1; }
        if (((t >> (k * 8)) & 255) != peek8(isb + xk)) { schlecht := schlecht + 1; }
        if (((m >> (k * 8)) & 255) != peek8(mt + xk * 256 + yk)) { schlecht := schlecht + 1; }
        k := k + 1;
      }
      a := a + 1;
    }
  }
  PrintStr("sbox-mul="); PrintLn(schlecht);

  // FIPS-197 C.1 und C.3, dann 2000 Zufallsbloecke GFNI gegen Tabelle.
  var key: int64 := alloc(32); var st: int64 := alloc(16); var st2: int64 := alloc(16); var rk: int64 := alloc(240);
  var kl: int64 := 16;
  while (kl <= 32) {
    var i: int64 := 0;
    while (i < 32) { poke8(key + i, i); i := i + 1; }
    var w0: int64 := 0x30047B6AD8E0C469; var w1: int64 := 0x5AC5B47080B7CDD8;
    if (kl == 32) { w0 := 0xBF456751CAB7A28E; w1 := 0x8960494B9049FCEA; }
    var weg: int64 := 0;
    while (weg < 2) {
      if (weg == 0) { AesCoreNurGfni(); } else { AesCoreNurSoftware(1); }
      i := 0; while (i < 16) { poke8(st + i, i * 17); i := i + 1; }
      AesCoreEncBlock(st, rk, AesCoreKeyExpand(key, kl, rk));
      if (peek64(st) != w0 || peek64(st + 8) != w1) { schlecht := schlecht + 1; PrintStr("KAT "); PrintLn(kl * 10 + weg); }
      weg := weg + 1;
    }
    var r: int64 := 0;
    while (r < 1000) {
      i := 0; while (i < 32) { poke8(key + i, zufall()); i := i + 1; }
      i := 0; while (i < 16) { var v: int64 := zufall(); poke8(st + i, v); poke8(st2 + i, v); i := i + 1; }
      AesCoreNurGfni();     AesCoreEncBlock(st, rk, AesCoreKeyExpand(key, kl, rk));
      AesCoreNurSoftware(1); AesCoreEncBlock(st2, rk, AesCoreKeyExpand(key, kl, rk));
      if (peek64(st) != peek64(st2) || peek64(st + 8) != peek64(st2 + 8)) { schlecht := schlecht + 1; }
      r := r + 1;
    }
    kl := kl + 16;
  }
  PrintStr("abweichungen="); PrintLn(schlecht);
  return 0;
}
LYX
cat > "$TMP/d.lyx" <<'LYX'
fn main(): int64 { return gfni_sbox64(0) & 1; }
LYX

baue "$TMP/w.lyx" "$TMP/ohne" || { ende; exit 1; }
baue "$TMP/w.lyx" "$TMP/mit" --target-cpu=gfni || { ende; exit 1; }
for m in "S-Box:$SBOX" "inverse-S-Box:$INV" "GF-Mul:$MUL"; do
  hat      "$TMP/mit"  "${m%:*}" "${m#*:}"
  hatnicht "$TMP/ohne" "${m%:*}" "${m#*:}"
done
baue "$TMP/d.lyx" "$TMP/d1" && bricht_ab "$TMP/d1" gfni_sbox64
baue "$TMP/d.lyx" "$TMP/lx" --target=lyxos --target-cpu=gfni && hat "$TMP/lx" "lyxos: S-Box" "$SBOX"
# Zusage je Funktion ueber @cpu statt ueber die Kommandozeile.
printf '@cpu(gfni)\nfn f(x: int64): int64 { return gfni_sbox64(x); }\nfn main(): int64 { return f(0) & 1; }\n' > "$TMP/at.lyx"
baue "$TMP/at.lyx" "$TMP/at" && hat "$TMP/at" "@cpu(gfni): S-Box" "$SBOX"
wert "$TMP/mit" gfni "^abweichungen=0$"
ende
