#!/usr/bin/env bash
# tests/std_lfd_viele_3992_test.sh — #3992: std.lfd_parser verliert keine Knoten (1, 100, 100000 Eigenschaften)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Kinderzahl = Eingabe" 'import std.alloc;
import std.string;
import std.lfd_parser;
fn P(n: int64) {
  var s: int64 := alloc(3 * n + 16);
  var h: pchar := "form{"c; var k: int64 := 0; while (k < 5) { poke8(s + k, StrCharAt(h, k)); k += 1; }
  var w: int64 := s + 5; var i: int64 := 0;
  while (i < n) { poke8(w, 97); poke8(w + 1, 58); poke8(w + 2, 49); w += 3; i += 1; }
  poke8(w, 125); poke8(w + 1, 0);
  var r: int64 := LFDParseString(s as pchar);
  PrintInt(LFDGetNodeChildCount(r)); PrintStr(" "); PrintInt(LFDGetErrorCount(0)); PrintStr(" "); PrintInt(LFDGetNodeIntVal(LFDGetNodeChild(r, n - 1))); PrintStr("\n");
}
fn main(): int64 { P(1); P(10); P(60); P(100); P(500); P(100000); return 0; }' "1 0 1
10 0 1
60 0 1
100 0 1
500 0 1
100000 0 1"

ende
