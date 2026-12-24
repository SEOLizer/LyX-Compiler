#!/usr/bin/env bash
# tests/std_yaml_lesen_3989_test.sh — #3989: std.yaml liest Skalare wie PyYAML (Zitate, Block, Plain, Zahlen, Bool)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Skalare wie PyYAML" "$(cat <<'LYX'
import std.alloc;
import std.string;
import std.yaml;
fn T(s: pchar) {
  PrintStr("[");
  var i: int64 := 0;
  while (StrCharAt(s, i) != 0) {
    var c: int64 := StrCharAt(s, i) & 255;
    if (c == 10) { PrintStr("\\n"); } else if (c == 9) { PrintStr("\\t"); }
    else { var b: int64 := alloc(2); poke8(b, c); poke8(b + 1, 0); PrintStr(b as pchar); }
    i += 1;
  }
  PrintStr("]\n");
}
fn G(doc: pchar, key: pchar) { T(GetString(ParseString(doc), key, "DFLT")); }
fn main(): int64 {
  G("a: \"q x\""c, "a"c);
  G("a: 'it''s'"c, "a"c);
  G("a: \"x # y\""c, "a"c);
  G("a: b#c"c, "a"c);
  G("a: \"l\\nm\""c, "a"c);
  G("a: |\n  l1\n  l2\nb: 2"c, "a"c);
  G("a: >\n  l1\n  l2\nb: 2"c, "a"c);
  G("a: multi\n  line"c, "a"c);
  G("a: |-\n  l1\n\n  l2\n"c, "a"c);
  G("a: |+\n  l1\n\nb: 2"c, "a"c);
  G("a: >\n  l1\n\n  l2\n    tief\n  l3\nb: 2"c, "a"c);
  G("a: |2\n    x\n  y"c, "a"c);
  G("a: \"m1\n  m2\n\n  m3\""c, "a"c);
  G("a: 'p\n  q'"c, "a"c);
  G("a: \"\\u00e4\\x41\\U0001F600\\t|\""c, "a"c);
  G("a: p1\n\n  p2 # k\nb: 2"c, "a"c);
  G("a: x # c"c, "a"c);
  G("a: \"#\"  # c"c, "a"c);
  G("a: |\n  # kein Kommentar\n  t\n"c, "a"c);
  G("a: \"\""c, "a"c);
  G("a: ~"c, "a"c);
  G("a: null"c, "a"c);
  G("a: \"null\""c, "a"c);
  G("\"a b\": 1"c, "a b"c);
  G("- 1\n- 2"c, "0"c);
  G("- 1\n- \"x # y\""c, "1"c);
  G("a: [1, \"b,c\", d]"c, "a.1"c);
  G("p:\n  a: |\n    z: 9\n  c: 3"c, "p.c"c);
  G("a: |\n  z: 9\n"c, "a.z"c);
  G("s:\n  - a#b\n  - \"q\" # k\n"c, "s.x"c);
  G("a: x\n  k: v"c, "a"c);
  G("a: \"offen"c, "a"c);
  G("a: \"\\q\""c, "a"c);
  var s: int64 := ParseString("s:\n  - a#b\n  - \"x # y\" # k\n"c);
  var a: int64 := GetArray(s, "s");
  T(GetString(a, "0", "DFLT")); T(GetString(a, "1", "DFLT"));
  return 0;
}
LYX
)" "$(cat <<'OUT'
[q x]
[it's]
[x # y]
[b#c]
[l\nm]
[l1\nl2\n]
[l1 l2\n]
[multi line]
[l1\n\nl2]
[l1\n\n]
[l1\nl2\n  tief\nl3\n]
[  x\ny]
[m1 m2\nm3]
[p q]
[äA😀\t|]
[p1\np2]
[x]
[#]
[# kein Kommentar\nt\n]
[]
[DFLT]
[DFLT]
[null]
[1]
[1]
[x # y]
[b,c]
[3]
[DFLT]
[DFLT]
[x]
[DFLT]
[DFLT]
[a#b]
[x # y]
OUT
)"

aus "GetInt, GetBool, GetFloat" "$(cat <<'LYX'
import std.alloc;
import std.string;
import std.yaml;
fn N(doc: pchar) { PrintInt(GetInt(ParseString(doc), "a", 0 - 99)); PrintStr(" "); }
fn Bo(doc: pchar) { if (GetBool(ParseString(doc), "a", false)) { PrintStr("t"); } else { PrintStr("f"); } if (GetBool(ParseString(doc), "a", true)) { PrintStr("t "); } else { PrintStr("f "); } }
fn Fl(doc: pchar) { var m: int64 := alloc(8); pokef64(m, GetFloat(ParseString(doc), "a", 7.0)); PrintInt(peek64(m)); PrintStr(" "); }
fn main(): int64 {
  N("a: +7"c); N("a: 0x1F"c); N("a: 0o17"c); N("a: 1_000"c); N("a: 12abc"c); N("a: abc"c); N("a: 99999999999999999999"c); N("a: \"5\""c); N("a: -7"c); N("a: -9223372036854775808"c); N("a: 9223372036854775808"c); N("a: 0b101"c); N("a: _1"c); PrintStr("\n");
  Bo("a: off"c); Bo("a: tbd"c); Bo("a: 10"c); Bo("a: one"c); Bo("a: ok"c); Bo("a: on"c); Bo("a: false"c); Bo("a: no"c); Bo("a: true"c); Bo("a: YES"c); Bo("a: 0"c); Bo("a: 1"c); PrintStr("\n");
  Fl("a: 1e3"c); Fl("a: 1.5E-2"c); Fl("a: +2.5"c); Fl("a: 1_0.5"c); Fl("a: abc"c); PrintStr("\n");
  return 0;
}
LYX
)" "$(cat <<'OUT'
7 31 15 1000 -99 -99 -99 5 -7 -9223372036854775808 -99 5 -99 
ff ft ft ft ft tt ff ff tt tt ff tt 
4652007308841189376 4579800533065604792 4612811918334230528 4622100592565682176 4619567317775286272 
OUT
)"

ende
