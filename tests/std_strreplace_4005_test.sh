#!/usr/bin/env bash
# tests/std_strreplace_4005_test.sh — #4005: StrReplace ist linear in der Trefferzahl
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

# Quadratisch braeuchte der 2-MB-Fall Minuten, linear unter einer Sekunde.
AUS_FRIST=60
aus "2 Mio. Treffer, Ergebnis und dest==src" 'import std.alloc;
import std.string;
fn main(): int64 {
  var n: int64 := 2000000;
  var src: int64 := alloc(n + 1); var i: int64 := 0; while (i < n) { poke8(src + i, 97); i += 1; } poke8(src + n, 0);
  var d: int64 := alloc(2 * n + 16);
  PrintInt(StrReplaceLaenge(src as pchar, "a"c, "bb"c)); PrintStr(" ");
  StrReplace(d as pchar, src as pchar, "a"c, "bb"c);
  PrintInt(StrLen(d as pchar)); PrintStr(" "); PrintInt(peek8(d + 2 * n - 1)); PrintStr("\n");
  var e: int64 := alloc(64); var t: pchar := "aXbXcXX"c; i := 0; while (i <= 7) { poke8(e + i, peek8(t as int64 + i)); i += 1; }
  PrintStr(StrReplace(e as pchar, e as pchar, "X"c, "--"c)); PrintStr(" ");
  PrintStr(StrReplace(e as pchar, e as pchar, "--"c, ""c)); PrintStr(" ");
  PrintStr(StrReplace(e as pchar, e as pchar, "abc"c, "abcabc"c)); PrintStr("\n");
  return 0;
}' "4000000 4000000 98
a--b--c---- abc abcabc"

ende
