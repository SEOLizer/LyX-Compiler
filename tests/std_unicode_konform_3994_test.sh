#!/usr/bin/env bash
# tests/std_unicode_konform_3994_test.sh — #3994: Faltung gegen CaseFolding.txt, Grapheme gegen GraphemeBreakTest.txt (tests/data, Unicode-Lizenz daneben)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

AUS_FRIST=60

# Faltung: alle Codepoints 0..0x1FFFF gegen CaseFolding.txt 18.0.0 (C+S).
erwartet="$(grep -E '^[0-9A-F]+; [CS];' "$ROOT/tests/data/CaseFolding-18.0.0.txt" | while IFS='; ' read -r c s m _; do echo "$((16#$c)) $((16#$m))"; done)"
aus "UnicodeFoldFull wie CaseFolding.txt, ToLower unveraendert" 'import std.alloc;
import std.string;
import std.text;
import std.unicode_case;
fn E(a: pchar, b: pchar) { PrintInt(TextEqualsFold(TextFromPchar(a), TextFromPchar(b))); }
fn main(): int64 {
  var cp: int64 := 0;
  while (cp < 131072) { var f: int64 := UnicodeFoldFull(cp); if (f != cp) { PrintInt(cp); PrintStr(" "); PrintInt(f); PrintStr("\n"); } cp += 1; }
  E("µ"c, "μ"c); E("ſ"c, "s"c); E("ϐ"c, "β"c); E("ϑ"c, "θ"c); E("ϵ"c, "ε"c); E("ϰ"c, "κ"c); E("A"c, "a"c);
  PrintStr(" "); PrintInt(TextEqualsFold(TextToLowerFull(TextFromPchar("µſ"c)), TextFromPchar("μs"c)));
  PrintInt(UnicodeToLowerFull(181)); PrintStr("\n");
  return 0;
}' "$erwartet
1111111 1181"

cp "$ROOT/tests/data/GraphemeBreakTest-17.0.0.txt" "$TMP/gbt.txt"
aus "GraphemeBreakTest.txt 17.0.0: Next, Count, At" 'import std.alloc;
import std.string;
import std.text;
import std.fs;
import std.grapheme;
var buf: int64;
var n: int64;
fn At(i: int64): int64 { return peek8(buf + i) & 255; }
fn hex(c: int64): int64 { if (c >= 48 && c <= 57) { return c - 48; } if (c >= 65 && c <= 70) { return c - 55; } return -1; }
fn put(o: int64, cp: int64): int64 {
  if (cp < 128) { poke8(o, cp); return 1; }
  if (cp < 2048) { poke8(o, 192 + cp / 64); poke8(o+1, 128 + cp % 64); return 2; }
  if (cp < 65536) { poke8(o, 224 + cp / 4096); poke8(o+1, 128 + (cp/64) % 64); poke8(o+2, 128 + cp % 64); return 3; }
  poke8(o, 240 + cp / 262144); poke8(o+1, 128 + (cp/4096) % 64); poke8(o+2, 128 + (cp/64) % 64); poke8(o+3, 128 + cp % 64); return 4;
}
fn main(): int64 {
  buf := alloc(400000);
  n := ReadFile("gbt.txt"c, buf as pchar, 399999);
  var s: int64 := alloc(4000); var soll: int64 := alloc(4000);
  var i: int64 := 0; var zeile: int64 := 0; var faelle: int64 := 0; var falsch: int64 := 0;
  while (i < n) {
    zeile += 1;
    var w: int64 := 0; var k: int64 := 0; var v: int64 := 0; var ziffern: int64 := 0;
    while (i < n && At(i) != 10 && At(i) != 35) {
      var c: int64 := At(i);
      if (hex(c) >= 0) { v := v * 16 + hex(c); ziffern += 1; }
      else {
        if (ziffern > 0) { w += put(s + w, v); v := 0; ziffern := 0; }
        if (c == 195 && At(i+1) == 183) { poke64(soll + k * 8, w); k += 1; i += 1; }
      }
      i += 1;
    }
    while (i < n && At(i) != 10) { i += 1; }
    i += 1;
    if (k == 0) { continue; }
    // die letzte Grenze steht bei w (Textende)
    if (ziffern > 0) { w += put(s + w, v); }
    faelle += 1;
    var t: Text := TextFromUtf8(s, w);
    var gut: bool := TextGraphemeCount(t) == k - 1;
    var off: int64 := 0; var g: int64 := 0;
    while (off < w && gut) {
      if (off != peek64(soll + g * 8) || TextGraphemeByteOffset(t, g) != off) { gut := false; }
      var nx: int64 := TextGraphemeNext(t, off);
      if (TextByteLength(TextGraphemeAt(t, g)) != nx - off) { gut := false; }
      off := nx; g += 1;
    }
    if (g != k - 1) { gut := false; }
    if (!gut) { falsch += 1; if (falsch <= 8) { PrintStr("Zeile "); PrintInt(zeile); PrintStr("\n"); } }
  }
  PrintStr("faelle="); PrintInt(faelle); PrintStr(" falsch="); PrintInt(falsch); PrintStr("\n");
  return 0;
}' "faelle=$(grep -c '^÷' "$ROOT/tests/data/GraphemeBreakTest-17.0.0.txt") falsch=0"

ende
