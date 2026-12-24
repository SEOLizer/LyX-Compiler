#!/usr/bin/env bash
# tests/std_ini_lesen_3990_test.sh — #3990: std.ini GetBool/GetInt/GetFloat/GetString lesen die richtigen Werte
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "GetBool: ganze Woerter, sonst Vorgabe (beide Vorgaben)" 'import std.string;
import std.ini;
fn Bo(v: pchar) {
  var d: int64 := ParseString(StrConcat("[s]\na="c, v));
  if (GetBool(d, "s", "a", false)) { PrintStr("t"); } else { PrintStr("f"); }
  if (GetBool(d, "s", "a", true)) { PrintStr("t "); } else { PrintStr("f "); }
}
fn main(): int64 {
  Bo("off"c); Bo("no"c); Bo("false"c); Bo("0"c); Bo("on"c); Bo("Yes"c); Bo("TRUE"c); Bo("1"c);
  Bo("tbd"c); Bo("10"c); Bo("one"c); Bo("ok"c); Bo(""c);
  PrintStr("\n"); return 0;
}' "ff ff ff ff tt tt tt tt ft ft ft ft ft "

aus "Zahlen, Kommentarzeichen, leerer Wert" 'import std.alloc;
import std.string;
import std.ini;
fn T(s: pchar) { PrintStr("["); PrintStr(s); PrintStr("]\n"); }
fn main(): int64 {
  var d: int64 := ParseString("[s]\nf=1e3\nurl=http://h/#frag\nb=a#b\ns=x\\;y;z\ne=\nk:v\nc = x ; Kommentar\nh=y\t# K\nj= # nur Kommentar\nn=12abc\nbig=99999999999999999999\nm=-9223372036854775808\n"c);
  var m: int64 := alloc(8); pokef64(m, GetFloat(d, "s", "f", 0.0)); PrintInt(peek64(m)); PrintStr("\n");
  T(GetString(d, "s", "url", "DFLT")); T(GetString(d, "s", "b", "DFLT")); T(GetString(d, "s", "s", "DFLT")); T(GetString(d, "s", "e", "DFLT"));
  T(GetString(d, "s", "k", "DFLT")); T(GetString(d, "s", "c", "DFLT")); T(GetString(d, "s", "h", "DFLT")); T(GetString(d, "s", "j", "DFLT"));
  PrintInt(GetInt(d, "s", "n", 7)); PrintStr(" "); PrintInt(GetInt(d, "s", "big", 7)); PrintStr(" "); PrintInt(GetInt(d, "s", "e", 7)); PrintStr(" "); PrintInt(GetInt(d, "s", "m", 7)); PrintStr("\n");
  return 0;
}' "4652007308841189376
[http://h/#frag]
[a#b]
[x\;y]
[]
[DFLT]
[x]
[y]
[]
7 7 7 -9223372036854775808"

ende
