#!/usr/bin/env bash
# tests/std_strformat_3909_test.sh — #3909: StrFormat bemisst den Puffer nach den Argumenten
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Nachbarblock bleibt unberuehrt" 'import std.alloc;
import std.string;
fn Fill(n: int64): pchar { var p: int64 := alloc(n + 1); var i: int64 := 0; while (i < n) { poke8(p + i, 65); i += 1; } poke8(p + n, 0); return p as pchar; }
fn main(): int64 {
  var x: int64 := alloc(272);
  var y: int64 := alloc(272);
  poke8(y, 90);
  free(x, 272);
  var res: pchar := StrFormat("%s"c, Fill(600) as int64, 0, 0, 0, 0);
  PrintInt(peek8(y)); PrintStr(" "); PrintInt(StrLen(res)); PrintStr("\n");
  return 0;
}' "90 600"

aus "lange Argumente, breite Felder, kurze Formate" 'import std.alloc;
import std.string;
fn Fill(n: int64): pchar { var p: int64 := alloc(n + 1); var i: int64 := 0; while (i < n) { poke8(p + i, 65); i += 1; } poke8(p + n, 0); return p as pchar; }
fn L(n: int64) {
  var w: pchar := Fill(400);
  var r: pchar := StrFormat("<%s>"c, Fill(n) as int64, 0, 0, 0, 0);
  PrintInt(StrLen(r)); PrintStr(" "); PrintInt(StrLen(w)); PrintStr("\n");
}
fn main(): int64 {
  L(0); L(271); L(272); L(273); L(5000); L(100000);
  var a: pchar := StrFormat("%s%s%s%08x%d"c, Fill(900) as int64, Fill(900) as int64, Fill(900) as int64, 255, 7);
  PrintInt(StrLen(a)); PrintStr(" "); PrintStr(a + 2700); PrintStr("\n");
  var b: pchar := StrFormat("%09999x|"c, 255, 0, 0, 0, 0);
  PrintInt(StrLen(b)); PrintStr(" "); PrintStr(b + 9995); PrintStr("\n");
  PrintStr(StrFormat("%d %s %x %08x %%"c, 0 - 42, "ab"c as int64, 255, 4096, 0)); PrintStr("\n");
  PrintStr(StrFormat("%d"c, 0 - 9223372036854775807 - 1, 0, 0, 0, 0)); PrintStr("\n");
  return 0;
}' "2 400
273 400
274 400
275 400
5002 400
100002 400
2709 000000ff7
10000 00ff|
-42 ab ff 00001000 %
-9223372036854775808"

ende
