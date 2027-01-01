#!/usr/bin/env bash
# tests/ghash_vpclmul_2663_test.sh -- GHASH mit aggregierter Reduktion,
# VPCLMULQDQ auf ymm (#2663). Zusage --target-cpu=vpclmulqdq.
#
#   Teil 1 (ueberall): Bytes am Erzeugnis, mit und ohne Zusage.
#   Teil 2 (Werte): ghash_blocks4 gegen ghash_blocks, AesGcmGhash gegen den
#           bitweisen Weg. Ohne das Merkmal laeuft nur der Rueckfall (SKIP).
#   Teil 3 (nur mit Merkmal): Wycheproof mit zugesagtem Weg.
set -u
. "$(dirname "$0")/lib/x86_hw.sh"

# vpclmulqdq $0x00,ymm10,ymm1,ymm3
MUSTER="c4c37544da00"
cat > "$TMP/d.lyx" <<'LYX'
import std.alloc;
fn main(): int64 { var p: int64 := alloc(64); ghash_blocks4(p, p, p, 1); return 0; }
LYX
cat > "$TMP/w.lyx" <<'LYX'
unit main;
import std.io;
import std.alloc;
import std.cpu.features;
import std.crypto.aesgcm;

var saat: int64 := 1;
fn fuelle(p: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { saat := (saat * 1103515245 + 12345) & 0x7FFFFFFF; poke8(p + i, (saat >> 16) & 255); i := i + 1; }
}
fn abw(a: int64, b: int64): int64 {
  var i: int64 := 0; var n: int64 := 0;
  while (i < 16) { if (peek8(a + i) != peek8(b + i)) { n := 1; } i := i + 1; }
  return n;
}

fn main(): int64 {
  var h: int64 := alloc(16);
  var d: int64 := alloc(20000);
  var o1: int64 := alloc(16);
  var o2: int64 := alloc(16);
  var schlecht: int64 := 0;
  var faelle: int64 := 0;
  var runde: int64 := 0;
  var da: int64 := 0;
  if (TARGET_HAS_VPCLMULQDQ != 0 && CpuHasVPCLMUL() != 0 && CpuHasAVX2() != 0) { da := 1; }
  if (da == 0) { PrintStrLn("KEIN-MERKMAL vpclmulqdq"); }
  while (runde < 40) {
    fuelle(h, 16);
    fuelle(d, 20000);
    // Alle Laengen 0..400 (jede Restlaenge, mit und ohne Teilblock), dazu gross.
    var len: int64 := 0;
    while (len <= 16391) {
      AesGcmNurSoftware(0); AesGcmGhash(h, d, len, o1);
      AesGcmNurSoftware(1); AesGcmGhash(h, d, len, o2);
      schlecht := schlecht + abw(o1, o2);
      faelle := faelle + 1;
      if (len < 400 && runde < 3) { len := len + 1; }
      else if (len < 400) { len := len + 37; }
      else if (len < 16000) { len := len + 3989; }
      else { len := len + 35; }
    }
    // Das Builtin selbst: 1..6 Gruppen mit Z != 0 gegen ghash_blocks.
    if (da != 0) {
      var hp: int64 := alloc(64);
      var nz: int64 := alloc(16);
      var z1: int64 := alloc(16);
      var z2: int64 := alloc(16);
      poke64(nz, 0); poke64(nz + 8, 0);
      poke64(hp + 48, peek64(h)); poke64(hp + 56, peek64(h + 8));
      var p: int64 := 32;
      while (p >= 0) {
        poke64(hp + p, peek64(hp + p + 16)); poke64(hp + p + 8, peek64(hp + p + 24));
        ghash_blocks(hp + p, h, nz, 1);
        p := p - 16;
      }
      var g: int64 := 0;
      while (g <= 6) {
        fuelle(z1, 16);
        poke64(z2, peek64(z1)); poke64(z2 + 8, peek64(z1 + 8));
        ghash_blocks4(z1, hp, d, g);
        ghash_blocks(z2, h, d, g * 4);
        schlecht := schlecht + abw(z1, z2);
        faelle := faelle + 1;
        g := g + 1;
      }
    }
    runde := runde + 1;
  }
  PrintStr("faelle="); PrintLn(faelle);
  PrintStr("abweichungen="); PrintLn(schlecht);

  // Durchsatz (nur zur Kenntnis): 1 MiB, bestes von 15, Nanosekunden.
  var gross: int64 := alloc(1048576);
  fuelle(gross, 1048576);
  AesGcmNurSoftware(0);
  var best: int64 := 0x7FFFFFFFFFFF;
  var ts: int64 := alloc(16);
  var i: int64 := 0;
  while (i < 15) {
    clock_gettime(1, ts);
    var t0: int64 := peek64(ts) * 1000000000 + peek64(ts + 8);
    AesGcmGhash(h, gross, 1048576, o1);
    clock_gettime(1, ts);
    var t: int64 := peek64(ts) * 1000000000 + peek64(ts + 8) - t0;
    if (t < best) { best := t; }
    i := i + 1;
  }
  PrintStr("ns_1MiB="); PrintLn(best);
  return 0;
}
LYX

baue "$TMP/d.lyx" "$TMP/ohne" || { ende; exit 1; }
baue "$TMP/d.lyx" "$TMP/mit" --target-cpu=vpclmulqdq || { ende; exit 1; }
hat      "$TMP/mit"  "VPCLMULQDQ ymm" "$MUSTER"
hatnicht "$TMP/ohne" "VPCLMULQDQ ymm" "$MUSTER"
bricht_ab "$TMP/ohne" ghash_blocks4

baue "$TMP/w.lyx" "$TMP/w1" || { ende; exit 1; }
baue "$TMP/w.lyx" "$TMP/w2" --target-cpu=vpclmulqdq || { ende; exit 1; }
hat      "$TMP/w2" "AesGcmGhash: aggregierter Weg" "$MUSTER"
hatnicht "$TMP/w1" "AesGcmGhash: aggregierter Weg" "$MUSTER"
echo "  -- ohne Zusage (blockweise):"
aus="$("$TMP/w1" 2>&1)"; echo "$aus" | sed 's/^/    /'
if echo "$aus" | grep -q "^abweichungen=0$"; then ok "ohne Zusage: blockweise == bitweise"; else no "ohne Zusage" "$aus"; fi
echo "  -- mit Zusage:"
wert "$TMP/w2" vpclmulqdq "^abweichungen=0$"

if "$TMP/w2" | grep -q "^KEIN-MERKMAL"; then
  echo "SKIP Wycheproof mit aggregiertem Weg: Merkmal fehlt"
else
  printf '#!/bin/sh\nexec "%s" "$@" --target-cpu=vpclmulqdq\n' "$LYXC" > "$TMP/lyxc-vp"; chmod +x "$TMP/lyxc-vp"
  if LYXC="$TMP/lyxc-vp" bash "$ROOT/tests/crypto_wycheproof_test.sh" >"$TMP/wy.log" 2>&1; then ok "Wycheproof mit vpclmulqdq"; else no "Wycheproof mit vpclmulqdq" "$(tail -5 "$TMP/wy.log")"; fi
fi
ende
