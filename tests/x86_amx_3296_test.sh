#!/usr/bin/env bash
# tests/x86_amx_3296_test.sh -- NnDenseS8 ueber AMX-TMUL (TDPBSSD, #3296),
# Zusage --target-cpu=amxint8. Werte nur auf Intel ab Sapphire Rapids.
set -u
. "$(dirname "$0")/lib/x86_hw.sh"
TD="c4e26b5ec1"    # tdpbssd tmm2,tmm1,tmm0

cat > "$TMP/w.lyx" <<'LYX'
unit main;
import std.io;
import std.alloc;
import std.nn_int8;

var saat: int64 := 11;
fn zufall(): int64 { saat := (saat * 1103515245 + 12345) & 0x7FFFFFFF; return (saat >> 16) & 255; }
fn s8(x: int64): int64 { x := x & 255; if (x > 127) { return x - 256; } return x; }

fn main(): int64 {
  if (NnAmxVerfuegbar() == 0) { PrintStrLn("KEIN-MERKMAL amxint8"); }
  var zl: int64 := alloc(64); var sl: int64 := alloc(64);
  var nz: int64 := 0;
  poke64(zl, 1); poke64(zl+8, 15); poke64(zl+16, 16); poke64(zl+24, 17); poke64(zl+32, 32); poke64(zl+40, 53);
  poke64(sl, 1); poke64(sl+8, 63); poke64(sl+16, 64); poke64(sl+24, 65); poke64(sl+32, 128); poke64(sl+40, 200); poke64(sl+48, 1027); poke64(sl+56, 65536);
  var schlecht: int64 := 0; var faelle: int64 := 0;
  var muster: int64 := 0;
  while (muster < 3) {
    var zi: int64 := 0;
    while (zi < 6) {
      var si: int64 := 0;
      while (si < 8) {
        var rows: int64 := peek64(zl + zi * 8); var cols: int64 := peek64(sl + si * 8);
        si := si + 1;
        if (cols == 65536 && rows != 17) { continue; }
        var w: int64 := alloc(rows * cols); var x: int64 := alloc(cols);
        var ws: int64 := alloc(rows * 8); var b: int64 := alloc(rows * 8); var y: int64 := alloc(rows * 8);
        var i: int64 := 0;
        while (i < rows * cols) { var v: int64 := zufall(); if (muster == 1) { v := 128; } if (muster == 2) { v := 127; } poke8(w + i, v); i := i + 1; }
        i := 0;
        while (i < cols) { var u: int64 := zufall(); if (muster != 0) { u := 128; } poke8(x + i, u); i := i + 1; }
        i := 0;
        while (i < rows) { pokef64(ws + i * 8, 1.0); pokef64(b + i * 8, 0.0); pokef64(y + i * 8, 12345.0); i := i + 1; }
        NnDenseS8(w, ws, rows, cols, x, 1.0, b, y);
        var r: int64 := 0;
        while (r < rows) {
          var s: int64 := 0; var c: int64 := 0;
          while (c < cols) { s := s + s8(peek8(w + r * cols + c)) * s8(peek8(x + c)); c := c + 1; }
          if ((peekf64(y + r * 8) as int64) != s) { schlecht := schlecht + 1; }
          r := r + 1;
        }
        faelle := faelle + 1;
        free(w, rows * cols); free(x, cols); free(ws, rows * 8); free(b, rows * 8); free(y, rows * 8);
      }
      zi := zi + 1;
    }
    muster := muster + 1;
  }
  PrintStr("faelle="); PrintLn(faelle);
  PrintStr("abweichungen="); PrintLn(schlecht);
  return 0;
}
LYX
cat > "$TMP/d.lyx" <<'LYX'
import std.alloc;
fn main(): int64 { var p: int64 := alloc(4096); amx_gemv_s8(p, p, p, 64); return 0; }
LYX

baue "$TMP/w.lyx" "$TMP/ohne" || { ende; exit 1; }
baue "$TMP/w.lyx" "$TMP/mit" --target-cpu=amxint8 || { ende; exit 1; }
hat      "$TMP/mit"  "TDPBSSD" "$TD"
hatnicht "$TMP/ohne" "TDPBSSD" "$TD"
baue "$TMP/d.lyx" "$TMP/d1" && bricht_ab "$TMP/d1" amx_gemv_s8
# @cpu(amxint8) ist das hoechste Merkmalsbit (44): die Maske darf nicht kappen.
printf 'import std.alloc;\n@cpu(amxint8)\nfn f(p: int64): void { amx_gemv_s8(p, p, p, 64); }\nfn main(): int64 { var p: int64 := alloc(4096); f(p); return 0; }\n' > "$TMP/at.lyx"
baue "$TMP/at.lyx" "$TMP/at" && hat "$TMP/at" "@cpu(amxint8): TDPBSSD" "$TD"
wert "$TMP/mit" amxint8 "^abweichungen=0$"
ende
