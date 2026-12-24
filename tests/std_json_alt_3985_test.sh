#!/usr/bin/env bash
# tests/std_json_alt_3985_test.sh — #3985: std.json parseValue/parseArray/isValidJSON auf dem Baumparser
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "isValidJSON/parseValue/parseArray wie RFC 8259" "$(cat <<'LYX'
import std.alloc;
import std.string;
import std.json;
var o: pchar;
fn V(s: pchar) {
  var v: bool := isValidJSON(s);
  var t: int64 := parseValue(o, s);
  if (v) { PrintStr("t"); } else { PrintStr("f"); }
  if (StrLen(s) != 0 && v != (t >= 0)) { PrintStr("!UNEINIG!"); }
}
fn P(s: pchar) { var t: int64 := parseValue(o, s); PrintInt(t); PrintStr("["); PrintStr(o); PrintStr("]\n"); }
fn A(s: pchar) { var q: pchar := alloc(400) as pchar; PrintInt(parseArray(o, s)); PrintStr(" "); PrintStr(o); stringify(q, o); PrintStr(" "); PrintStr(q); PrintStr("\n"); }
fn Deep(d: int64) { var s: int64 := alloc(2 * d + 1); var i: int64 := 0; while (i < d) { poke8(s + i, 91); poke8(s + d + i, 93); i += 1; } poke8(s + 2 * d, 0); V(s as pchar); }
fn main(): int64 {
  o := alloc(1000) as pchar;
  V("01"c); V("00"c); V("-01"c); V("\"a\\x\""c); V("\"a\\u12\""c); V("\"a\\uZZZZ\""c); V("1e5"c); V(" 1"c); V("truex"c); V("nullx"c); V("falsehood"c); V("1"c); V("true"c); V("false"c); V("null"c); V("1."c); V(".5"c); V("+1"c); V("[abc]"c); V("{,,,}"c); V("[1,]"c); V("\"a\"x"c); V("[1,\"a|b\",[2,{\"k\":\"]\"}]]"c); V("\"\\u0041\\b\\f\\n\""c); V("{\"a\":1} "c); V("  -2.5e-3\n"c); V("["c); V("]"c); V(""c); PrintStr("\n");
  P("\"\\u0041\\b\\f\\n\""c); P(" 1e5 "c); P("\"\\ud83d\\ude00\""c); P(" [1, \"x\" ] "c); P("truex"c);
  A("[\"a\\\\\",1]"c); A("[\"a\\\\\",\"b\"]"c); A("[ 1 , \"a|b\\\"c,d\" , [2, 3] , {\"k\": \"]\"} ]"c);
  A("[1, 2"c); A("[abc]"c); A("[1] x"c);
  Deep(128); Deep(129); PrintStr("\n");
  return 0;
}
LYX
)" "$(cat <<'OUT'
ffffffttfffttttfffffffttttfff
3[A
]
2[1e5]
3[😀]
4[1|"x"]
-1[]
0 "a\\\\"|1 ["a\\",1]
0 "a\\\\"|"b" ["a\\","b"]
0 1|"a\|b\\"c,d"|[2, 3]|{"k": "]"} [1,"a|b\"c,d",[2, 3],{"k": "]"}]
3  []
1  []
1  []
tf
OUT
)"

ende
