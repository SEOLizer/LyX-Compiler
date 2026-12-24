#!/usr/bin/env bash
# tests/std_lfd_fehler_3914_test.sh — #3914: Getter auf dem Fehlerwert von LFDParseString stuerzen nicht ab
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Fehlerwert und alle Getter" 'import std.alloc;
import std.string;
import std.lfd_parser;
fn P(src: pchar) {
  var r: int64 := LFDParseString(src);
  var b: int64 := alloc(16); poke8(b, 88); poke8(b + 1, 0);
  PrintInt(r); PrintStr(" "); PrintInt(LFDGetNodeType(r)); PrintInt(LFDGetNodeChild(r, 0)); PrintInt(LFDGetNodeChildCount(r));
  PrintInt(LFDGetNodeTextLen(r)); PrintInt(StrLen(LFDGetNodeText(r))); PrintInt(LFDCopyNodeText(r, b, 16)); PrintInt(StrLen(b as pchar));
  PrintInt(LFDGetNodeValueLen(r)); PrintInt(StrLen(LFDGetNodeValue(r))); PrintInt(LFDCopyNodeValue(r, b, 16));
  PrintInt(LFDGetNodeIntVal(r)); PrintInt(LFDIsWidget(r)); PrintInt(LFDIsContainer(r)); PrintStr("\n");
}
fn main(): int64 { P(""c); P("x"c); P("form"c); var g: int64 := LFDParseString("form { label { width: 3 } }"c); PrintInt(LFDGetNodeChildCount(g)); PrintStr("\n"); return 0; }' "-1 -1000000000000
-1 -1000000000000
-1 -1000000000000
1"

ende
