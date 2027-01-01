#!/usr/bin/env bash
# tests/x86_avx512_maske_2896_test.sh -- AVX-512-Maskenregister: der Rest der
# 512-Bit-Schleife laeuft maskiert ueber k1, ohne skalare Schleife (#2896).
# Ein Rest, der ein Vielfaches von 16 Byte ist, geht ohne Maske in die
# ymm/xmm-Stufe (maskiert war er auf Zen4 bei n=100 rund 16 % langsamer). f32/f64/i32/i64 brauchen AVX-512F, i8/i16
# wie schon vorher AVX-512BW.
#
# Werte nur auf AVX-512: jede Laenge 0..130, dazu 255/1000/10007; die Felder
# enden an einer NICHT abgebildeten Seite (Lesen oder Schreiben dahinter =
# SIGSEGV), vor und hinter dem Ziel liegen Waechterbytes.
set -u
. "$(dirname "$0")/lib/x86_hw.sh"

python3 -I - "$TMP/w.lyx" <<'PY'
import sys
# name, breite, lesen, schreiben, op, maske
T = [("add8",1,"peek8","poke8","+",0xFF), ("sub8",1,"peek8","poke8","-",0xFF),
     ("add16",2,"peek16","poke16","+",0xFFFF), ("mul16",2,"peek16","poke16","*",0xFFFF),
     ("add32",4,"peek32","poke32","+",0xFFFFFFFF), ("sub32",4,"peek32","poke32","-",0xFFFFFFFF),
     ("mul32",4,"peek32","poke32","*",0xFFFFFFFF), ("add64",8,"peek64","poke64","+",None),
     ("sub64",8,"peek64","poke64","-",None)]
s = ["unit main;", "import std.io;", "import std.cpu.features;", ""]
for n,w,r,p,op,m in T:
    idx = "i" if w == 1 else "i * %d" % w
    def expr(i):
        e = "%s(a + %s) %s %s(b + %s)" % (r, i, op, r, i)
        return "(%s) & 0x%X" % (e, m) if m else e
    s.append("fn %s(a: int64, b: int64, c: int64, n: int64): void { var i: int64 := 0; while (i < n) { %s(c + %s, %s); i := i + 1; } }" % (n, p, idx, expr(idx)))
    # Referenz rueckwaerts: diese Form vektorisiert der Compiler nicht.
    s.append("fn ref_%s(a: int64, b: int64, c: int64, n: int64): void { var i: int64 := n - 1; while (i >= 0) { %s(c + %s, %s); i := i - 1; } }" % (n, p, idx, expr(idx)))
s.append("""
// Feld von `len` Byte, das an der unabgebildeten Seite endet.
fn amRand(len: int64): int64 {
  var seiten: int64 := 25;
  var p: int64 := mmap(0, (seiten + 1) * 4096, 3, 34, -1, 0);
  munmap(p + seiten * 4096, 4096);
  var i: int64 := 0;
  while (i < seiten * 4096) { poke8(p + i, 0xA5); i := i + 1; }
  return p + seiten * 4096 - len;
}
var saat: int64 := 5;
fn fuelle(p: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { saat := (saat * 1103515245 + 12345) & 0x7FFFFFFF; poke8(p + i, (saat >> 16) & 255); i := i + 1; }
}
fn gleich(a: int64, b: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i < n) { if (peek8(a + i) != peek8(b + i)) { return 1; } i := i + 1; }
  return 0;
}
""")
b = ["fn main(): int64 {",
 "  if (CpuHasAVX512F() == 0) { PrintStrLn(\"KEIN-MERKMAL avx512\"); }",
 "  var max: int64 := 10007 * 8;",
 "  var ea: int64 := amRand(max); var eb: int64 := amRand(max); var ec: int64 := amRand(max);",
 "  var soll: int64 := amRand(max);",
 "  var schlecht: int64 := 0; var faelle: int64 := 0;",
 "  var n: int64 := 0;",
 "  while (n <= 10007) {"]
for n,w,*_ in T:
    b += ["    {",
     "      var L: int64 := n * %d;" % w,
     "      var a: int64 := ea + max - L; var bb: int64 := eb + max - L; var c: int64 := ec + max - L;",
     "      fuelle(a, L); fuelle(bb, L);",
     "      var k: int64 := 1; while (k <= 128) { poke8(c - k, 0x5A); k := k + 1; }",
     "      %s(a, bb, c, n); ref_%s(a, bb, soll, n);" % (n, n),
     "      if (gleich(c, soll, L) != 0) { schlecht := schlecht + 1; PrintStr(\"%s n=\"); PrintLn(n); }" % n,
     "      k := 1; while (k <= 128) { if (peek8(c - k) != 0x5A) { schlecht := schlecht + 1; } k := k + 1; }",
     "      faelle := faelle + 1;",
     "    }"]
b += ["    if (n < 130) { n := n + 1; } else if (n == 130) { n := 255; } else if (n == 255) { n := 1000; } else if (n == 1000) { n := 10007; } else { n := 10008; }",
 "  }"]
# Gleitkomma ueber die Feldoperationen (f32/f64, vier Rechenarten)
for ty, w in (("f32", 4), ("f64", 8)):
    b += ["  n = 0;".replace("=", ":="), "  while (n <= 200) {",
      "    var a%s: parallel Array<%s> := parallel Array<%s>(n);" % (ty, ty, ty),
      "    var b%s: parallel Array<%s> := parallel Array<%s>(n);" % (ty, ty, ty),
      "    var i: int64 := 0;",
      "    while (i < n) { a%s[i] := (i * 7 %% 97 + 1) as f64; b%s[i] := (i %% 13 + 3) as f64; i := i + 1; }" % (ty, ty)]
    for k, op in enumerate("+-*/"):
        b += ["    var c%d: parallel Array<%s> := a%s %s b%s;" % (k, ty, ty, op, ty),
          "    i := 0;",
          "    while (i < n) {",
          "      var x: f64 := a%s[i]; var y: f64 := b%s[i];" % (ty, ty),
          "      var e%s: parallel Array<%s> := parallel Array<%s>(1);" % (ty, ty, ty),
          "      e%s[0] := x %s y;" % (ty, op),
          "      var got: f64 := c%d[i]; var want: f64 := e%s[0];" % (k, ty),
          "      if (got != want) { schlecht := schlecht + 1; PrintStr(\"%s%s n=\"); PrintLn(n); }" % (ty, op),
          "      i := i + 1;",
          "    }",
          "    faelle := faelle + 1;"]
    b += ["    n := n + 1;", "  }"]
b += ["  PrintStr(\"faelle=\"); PrintLn(faelle);", "  PrintStr(\"abweichungen=\"); PrintLn(schlecht);", "  return 0;", "}"]
open(sys.argv[1], "w").write("\n".join(s + b) + "\n")
PY

baue "$TMP/w.lyx" "$TMP/avx2"   --target-cpu=avx2   || { ende; exit 1; }
baue "$TMP/w.lyx" "$TMP/avx512" --target-cpu=avx512 || { ende; exit 1; }
hat      "$TMP/avx512" "kmovw k1,edx"            "c5f892ca"
hat      "$TMP/avx512" "kmovq k1,rdx"            "c4e1fb92ca"
hat      "$TMP/avx512" "vmovups zmm0{k1}{z} Last" "62f17cc9100407"
hat      "$TMP/avx512" "vmovupd Ablage{k1}"      "62f1fd49110402"
hat      "$TMP/avx512" "vmovdqu8 zmm0{k1}{z}"    "62f17fc96f0407"
hatnicht "$TMP/avx2"   "kmovw k1,edx"            "c5f892ca"
hatnicht "$TMP/avx2"   "kmovq k1,rdx"            "c4e1fb92ca"
hatnicht "$TMP/avx2"   "EVEX-Last"               "62f17c..100407"
hat      "$TMP/avx512" "Rest-Weiche test cl,15; jz" "f6c10f74"
hatnicht "$TMP/avx2"   "Rest-Weiche test cl,15; jz" "f6c10f74"

erw="$("$TMP/avx2" 2>&1 | tail -2 | tr '\n' ' ')"
case "$erw" in *"abweichungen=0 "*) ok "Referenzlauf avx2: $erw" ;; *) no "Referenzlauf avx2" "$erw" ;; esac
if grep -qw avx512bw /proc/cpuinfo; then wert "$TMP/avx512" avx512-maske "^abweichungen=0$"
else echo "SKIP avx512-maske: diese CPU hat kein AVX-512 -- KEIN Nachweis der Werte"; fi
# Laufzeit kleiner und grosser n (nur zur Kenntnis): avx2-Bau (Nachlauf) gegen
# avx512-Bau (Maske). Nanosekunden je Aufruf, bestes von 15.
cat > "$TMP/z.lyx" <<'LYX'
unit main;
import std.io;
import std.alloc;
fn add32(a: int64, b: int64, c: int64, n: int64): void { var i: int64 := 0; while (i < n) { poke32(c + i * 4, (peek32(a + i * 4) + peek32(b + i * 4)) & 0xFFFFFFFF); i := i + 1; } }
fn main(): int64 {
  var a: int64 := alloc(40000); var b: int64 := alloc(40000); var c: int64 := alloc(40000);
  var ts: int64 := alloc(16);
  var ns: int64 := alloc(40);
  poke64(ns, 7); poke64(ns + 8, 8); poke64(ns + 16, 9); poke64(ns + 24, 100); poke64(ns + 32, 10000);
  var k: int64 := 0;
  while (k < 5) {
    var n: int64 := peek64(ns + k * 8);
    var best: int64 := 0x7FFFFFFFFFFF;
    var r: int64 := 0;
    while (r < 15) {
      clock_gettime(1, ts); var t0: int64 := peek64(ts) * 1000000000 + peek64(ts + 8);
      var j: int64 := 0; while (j < 10000) { add32(a, b, c, n); j := j + 1; }
      clock_gettime(1, ts); var t: int64 := peek64(ts) * 1000000000 + peek64(ts + 8) - t0;
      if (t < best) { best := t; }
      r := r + 1;
    }
    PrintStr("zeit n="); PrintStr(IntToStr(n)); PrintStr(" ns_je_10000="); PrintLn(best);
    k := k + 1;
  }
  return 0;
}
LYX
if grep -qw avx512f /proc/cpuinfo; then
  for s in avx2 avx512; do baue "$TMP/z.lyx" "$TMP/z$s" --target-cpu=$s && "$TMP/z$s" | sed "s/^/    $s /"; done
fi
ende
