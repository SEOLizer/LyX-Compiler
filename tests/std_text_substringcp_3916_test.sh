#!/usr/bin/env bash
# tests/std_text_substringcp_3916_test.sh — #3916: TextSubstringCp mit negativer Anzahl liefert leeren Text
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Grenzwerte" 'import std.string;
import std.text;
fn L(t: Text, a: int64, n: int64) { var r: Text := TextSubstringCp(t, a, n); PrintInt(TextByteLength(r)); PrintStr(" "); }
fn main(): int64 {
  var t: Text := TextFromPchar("häl€o"c);
  var max: int64 := 9223372036854775807;
  L(t, 3, 0 - 2); L(t, 3, 0 - max - 1); L(t, 3, 0); L(t, 1, 3); L(t, 3, 100); L(t, 1, max); L(t, 9, 2); L(t, 0, max);
  PrintStr("\n"); return 0;
}' "0 0 0 6 4 7 0 8 "

ende
