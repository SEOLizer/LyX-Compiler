#!/usr/bin/env bash
# tests/std_strtype_substring_3913_test.sh — #3913: String.Substring mit riesigem count bzw. start
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Grenzwerte" 'import std.string;
import std.strtype;
fn L(s: String, a: int64, n: int64) { var r: String := s.Substring(a, n); PrintInt(r.Length()); PrintStr(" "); }
fn main(): int64 {
  var s: String := StringFromPchar("hello"c);
  var max: int64 := 9223372036854775807;
  var min: int64 := 0 - max - 1;
  L(s, 1, 100); L(s, 1, max); L(s, 0, 0); L(s, 0, 0 - 1); L(s, 0, min);
  L(s, 5, 1); L(s, 6, 1); L(s, max, max); L(s, min, 2); L(s, 2, 2);
  PrintStr("\n"); return 0;
}' "4 4 0 0 0 0 0 0 2 2 "

aus "StrSubstring mit negativer Anzahl schreibt nicht vor das Ziel" 'import std.alloc;
import std.string;
fn main(): int64 {
  var b: int64 := alloc(32); poke8(b + 7, 88);
  StrSubstring((b + 8) as pchar, "hello"c, 1, -1);
  PrintInt(peek8(b + 7)); PrintInt(peek8(b + 8)); PrintStr("\n"); return 0;
}' "880"

ende
