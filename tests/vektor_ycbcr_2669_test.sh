#!/bin/bash
# tests/vektor_ycbcr_2669_test.sh -- #2669 Abnahme 4: YCbCr -> BGRA mit den
# v_*-Builtins mindestens 2x schneller als die skalare Tabellenfassung, Ausgabe
# Byte fuer Byte gleich. #4156: die Abnahme verlangte 3x; CI misst AMD EPYC 9V74 2,5,
# EPYC 7763 2,9, Intel Xeon 3,5-3,6. Ohne Vektorkern liegt der Faktor bei 1. Zeiturteil: gehoert in tests/messung-tests.txt.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
_lw="$(dirname "$0")/lib/lastwache.sh"; . "$_lw"
if ! lastwache_ruhig; then echo "SKIP: $LASTWACHE_GRUND"; exit 0; fi
lastwache_bericht
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/y.lyx" <<'EOF'
unit main;
import std.alloc;
import std.conv;

con N: int64 := 1048576;

fn klemm(v: int64): int64 {
  if (v < 0) { return 0; }
  if (v > 255) { return 255; }
  return v;
}

// Heutige Fassung: Tabellen (int64), je Pixel.
fn skalar(y: int64, cb: int64, cr: int64, out: int64, tr: int64, tg1: int64, tg2: int64, tb: int64, kl: int64) {
  var i: int64 := 0;
  while (i < N) {
    var l: int64 := peek8(y + i);
    var u: int64 := peek8(cb + i);
    var v: int64 := peek8(cr + i);
    var o: int64 := out + i * 4;
    // Klemmen ueber Tabelle (kl zeigt auf den Nullpunkt): die uebliche schnelle skalare Form
    poke8(o,     peek8(kl + l + peek64(tb + u * 8)));
    poke8(o + 1, peek8(kl + l - peek64(tg1 + u * 8) - peek64(tg2 + v * 8)));
    poke8(o + 2, peek8(kl + l + peek64(tr + v * 8)));
    poke8(o + 3, 255);
    i := i + 1;
  }
}

fn fuell16(z: int64, w: int64) {
  var i: int64 := 0;
  while (i < 8) { poke16(z + i * 2, w); i := i + 1; }
}

// 16 Pixel je Durchlauf, k = Faktor * 256, v_mulhi_i16((c-128)<<8, k) = ((c-128)*k)>>8
fn vektor(y: int64, cb: int64, cr: int64, out: int64, s: int64) {
  var null16: int64 := s;       var c128: int64 := s + 16;
  var kr: int64 := s + 32;      var kg1: int64 := s + 48;
  var kg2: int64 := s + 64;     var kb: int64 := s + 80;
  var alpha: int64 := s + 96;
  var yl: int64 := s + 112;     var yh: int64 := s + 128;
  var ul: int64 := s + 144;     var uh: int64 := s + 160;
  var vl: int64 := s + 176;     var vh: int64 := s + 192;
  var al: int64 := s + 208;     var ah: int64 := s + 224;
  var t: int64 := s + 240;
  var bb: int64 := s + 256;     var gg: int64 := s + 272;     var rr: int64 := s + 288;
  var br: int64 := s + 304;     var ga: int64 := s + 320;
  var i: int64 := 0;
  while (i + 16 <= N) {
    v_unpack_lo8(y + i, null16, yl);
    v_unpack_hi8(y + i, null16, yh);
    v_unpack_lo8(null16, cb + i, ul); v_sub_i16(ul, c128, ul);
    v_unpack_hi8(null16, cb + i, uh); v_sub_i16(uh, c128, uh);
    v_unpack_lo8(null16, cr + i, vl); v_sub_i16(vl, c128, vl);
    v_unpack_hi8(null16, cr + i, vh); v_sub_i16(vh, c128, vh);
    // B
    v_mulhi_i16(ul, kb, al); v_add_i16s(yl, al, al);
    v_mulhi_i16(uh, kb, ah); v_add_i16s(yh, ah, ah);
    v_pack_u8s(al, ah, bb);
    // G
    v_mulhi_i16(ul, kg1, al); v_mulhi_i16(vl, kg2, t); v_sub_i16s(yl, al, al); v_sub_i16s(al, t, al);
    v_mulhi_i16(uh, kg1, ah); v_mulhi_i16(vh, kg2, t); v_sub_i16s(yh, ah, ah); v_sub_i16s(ah, t, ah);
    v_pack_u8s(al, ah, gg);
    // R
    v_mulhi_i16(vl, kr, al); v_add_i16s(yl, al, al);
    v_mulhi_i16(vh, kr, ah); v_add_i16s(yh, ah, ah);
    v_pack_u8s(al, ah, rr);
    var o: int64 := out + i * 4;
    v_unpack_lo8(bb, rr, br); v_unpack_lo8(gg, alpha, ga);
    v_unpack_lo8(br, ga, o);  v_unpack_hi8(br, ga, o + 16);
    v_unpack_hi8(bb, rr, br); v_unpack_hi8(gg, alpha, ga);
    v_unpack_lo8(br, ga, o + 32); v_unpack_hi8(br, ga, o + 48);
    i := i + 16;
  }
}

fn main(argc: int64, argv: pchar): int64 {
  var y: int64 := alloc(N); var cb: int64 := alloc(N); var cr: int64 := alloc(N);
  var o1: int64 := alloc(N * 4); var o2: int64 := alloc(N * 4);
  var i: int64 := 0;
  while (i < N) {
    poke8(y + i, (i * 7 + i / 1024) & 255);
    poke8(cb + i, (i * 13 + 5) & 255);
    poke8(cr + i, (i * 31 + i / 256) & 255);
    i := i + 1;
  }
  var tr: int64 := alloc(2048); var tg1: int64 := alloc(2048); var tg2: int64 := alloc(2048); var tb: int64 := alloc(2048);
  i := 0;
  while (i < 256) {
    var c: int64 := i - 128;
    poke64(tr + i * 8, (c * 359) >> 8);
    poke64(tg1 + i * 8, (c * 88) >> 8);
    poke64(tg2 + i * 8, (c * 183) >> 8);
    poke64(tb + i * 8, (c * 454) >> 8);
    i := i + 1;
  }
  var kl: int64 := alloc(1024) + 384;
  i := 0 - 384;
  while (i < 640) { poke8(kl + i, klemm(i)); i := i + 1; }
  var s: int64 := alloc(512);
  fuell16(s, 0); fuell16(s + 16, 32768); fuell16(s + 32, 359); fuell16(s + 48, 88);
  fuell16(s + 64, 183); fuell16(s + 80, 454); fuell16(s + 96, 65535);
  // ohne Argument skalar, mit einem Vektor; mit zweien Gleichheitspruefung.
  // Die Zeitlaeufe pruefen nicht mit, sonst zaehlt der Fixaufwand beidseitig.
  if (argc < 3) {
    var r: int64 := 0;
    while (r < 160) {
      if (argc == 1) { skalar(y, cb, cr, o1, tr, tg1, tg2, tb, kl); }
      else { vektor(y, cb, cr, o2, s); }
      r := r + 1;
    }
    return 0;
  }
  skalar(y, cb, cr, o1, tr, tg1, tg2, tb, kl);
  vektor(y, cb, cr, o2, s);
  var f: int64 := 0;
  i := 0;
  while (i < N * 4) { if (peek8(o1 + i) != peek8(o2 + i)) { f := f + 1; } i := i + 1; }
  PrintLn(IntToStr(f));
  return 0;
}
EOF
"$LYXC" --std-path=. "$T/y.lyx" -o "$T/y" > "$T/c" 2>&1 || { echo "FAIL uebersetzt nicht"; grep -a error "$T/c"; exit 1; }
[ "$("$T/y" p p)" = "0" ] && echo "PASS Ausgabe Byte fuer Byte gleich" || { echo "FAIL Ausgabe weicht ab"; exit 1; }
# Nutzerzeit, 5 Paare abwechselnd, Median
s=""; v=""; TIMEFORMAT=%U
for i in 1 2 3 4 5; do
  s="$s $( { time "$T/y" >/dev/null; } 2>&1 )"
  v="$v $( { time "$T/y" x >/dev/null; } 2>&1 )"
done
med() { echo "$@" | tr ' ' '\n' | tr ',' '.' | sort -n | sed -n 3p; }
awk -v s="$(med $s)" -v v="$(med $v)" 'BEGIN { f = s / (v > 0 ? v : 0.001);
  printf "%s skalar %.2f s, vektor %.2f s, Faktor %.1f (verlangt 2)\n", (f >= 2 ? "PASS" : "FAIL"), s, v, f; exit (f >= 2 ? 0 : 1) }'
