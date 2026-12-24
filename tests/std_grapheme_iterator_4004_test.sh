#!/usr/bin/env bash
# tests/std_grapheme_iterator_4004_test.sh — #4004: TextGraphemeNext iteriert linear; TextGraphemeAt rechnet nur bis zum Index und legt nichts je Aufruf an
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

AUS_FRIST=40
# 400 000 Cluster: linear Sekundenbruchteile, die alte Rechnung je Aufruf
# (alle Grenzen neu) braeuchte Stunden.
aus "voller Durchlauf in der Frist; At/Offset/Count stimmen ueberein" 'import std.alloc;
import std.string;
import std.text;
import std.grapheme;
fn main(): int64 {
  var n: int64 := 400000;
  var b: int64 := alloc(n * 2 + 1);
  var i: int64 := 0;
  while (i < n) { poke8(b + 2*i, 195); poke8(b + 2*i + 1, 164); i += 1; }   // ä
  var t: Text := TextFromUtf8(b, n * 2);
  var off: int64 := 0; var k: int64 := 0;
  while (off < TextByteLength(t)) { off := TextGraphemeNext(t, off); k += 1; }
  PrintInt(k); PrintStr(" "); PrintInt(off); PrintStr(" ");
  PrintInt(TextGraphemeCount(t)); PrintStr(" ");
  PrintInt(TextGraphemeByteOffset(t, n - 1)); PrintStr(" ");
  PrintInt(TextByteLength(TextGraphemeAt(t, n - 1))); PrintStr(" ");
  PrintInt(TextGraphemeByteOffset(t, n)); PrintStr(" ");
  PrintInt(TextGraphemeByteOffset(t, -1)); PrintStr(" ");
  PrintInt(TextByteLength(TextGraphemeAt(t, n))); PrintStr(" ");
  PrintInt(TextGraphemeNext(t, -5)); PrintStr(" ");
  var s: Text := TextFromPchar("abc"c);
  var j: int64 := 0;
  while (j < 100000) { TextGraphemeByteOffset(s, 2); j += 1; }
  PrintStr("ok\n");
  return 0;
}' "400000 800000 400000 799998 2 -1 -1 0 800000 ok"

ende
