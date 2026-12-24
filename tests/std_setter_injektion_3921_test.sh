#!/usr/bin/env bash
# tests/std_setter_injektion_3921_test.sh — #3921: std.yaml/std.ini SetString ohne Schluessel-/Sektions-Injektion
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "yaml: Rundlauf, Nachbarn unveraendert" 'import std.alloc;
import std.string;
import std.yaml;
var werte: int64 := 0;
fn R(v: pchar) {
  var d: int64 := ParseString("a: 1\nz: 2\np:\n  q: 3\n"c);
  var ok: bool := SetString(d, "a", v);
  var g: pchar := GetString(d, "a", "DFLT");
  if (ok && StrEquals(g, v) && GetInt(d, "z", 0) == 2 && GetInt(d, "p.q", 0) == 3) { PrintStr("+"); }
  else { PrintStr("-["); PrintStr(d as pchar); PrintStr("]"); }
  ok := SetString(d, "p.q", v);
  if (ok && StrEquals(GetString(d, "p.q", "DFLT"), v) && StrEquals(GetString(d, "a", "DFLT"), v) && GetInt(d, "z", 0) == 2) { PrintStr("+"); }
  else { PrintStr("-["); PrintStr(d as pchar); PrintStr("]"); }
}
fn main(): int64 {
  R("v: #x"c); R("p\nz: 9"c); R("x #y"c); R("a;b:c"c); R("\"q\""c); R("it'\''s"c); R("  rand  "c); R(""c); R("~"c); R("null"c);
  R("|"c); R("> x"c); R("[1, 2]"c); R("{a: 1}"c); R("- x"c); R("&a"c); R("*a"c); R("# k"c); R("t\tr\r\\"c); R("ende:"c); R("gewoehnlich"c);
  PrintStr("\n");
  var d: int64 := ParseString("a: |\n  alt1\n  alt2\nb: multi\n  line\n\"c d\": 1\nm:\n  k: 1\nz: 2\n"c);
  SetString(d, "a", "neu"); SetString(d, "b", "x y"); SetString(d, "c d", "5");
  PrintStr(d as pchar);
  DeleteKey(d, "c d");
  PrintStr(d as pchar);
  if (SetString(d, "x\ny: 1", "v")) { PrintStr("angenommen "); }
  var g: int64 := alloc(70001); var i: int64 := 0; while (i < 70000) { poke8(g + i, 65); i += 1; } poke8(g + 70000, 0);
  if (SetString(d, "a", g as pchar)) { PrintStr("angenommen "); }
  PrintStr(GetString(d, "a", "DFLT")); PrintStr("\n");
  return 0;
}' "++++++++++++++++++++++++++++++++++++++++++
a: neu
b: x y
c d: 5
m:
  k: 1
z: 2
a: neu
b: x y
m:
  k: 1
z: 2
std.yaml: Set abgelehnt, Schluessel nicht schreibbar (#3921)
std.yaml: Set abgelehnt, Dokument wuerde zu gross (#3921)
neu"

aus "yaml: Set auf Abbildung/Folge wird abgelehnt, Dokument unveraendert" 'import std.alloc;
import std.string;
import std.yaml;
fn D(doc: pchar) {
  var d: int64 := ParseString(doc);
  var ok: bool := SetString(d, "s", "neu");
  SetInt(d, "s", 7);
  if (!ok && StrEquals(d as pchar, doc)) { PrintStr("+"); } else { PrintStr("-"); PrintStr(d as pchar); }
}
fn main(): int64 {
  D("s:\n  - a\n  - b\nz: 2\n"c); D("s:\n- a\n- b\nz: 2\n"c); D("s:\n  k: 1\nz: 2\n"c);
  var d: int64 := ParseString("s:\nz: 2\n"c);
  if (SetString(d, "s", "leer")) { PrintStr(GetString(d, "s", "DFLT")); }
  PrintStr("\n"); return 0;
}' "$(for i in 1 2 3 4 5 6; do printf 'std.yaml: Set abgelehnt, der Schluessel traegt eine Abbildung oder Folge (#3921)\n'; [ $((i % 2)) = 0 ] && printf '+'; done; printf 'leer')"

aus "ini: Rundlauf oder sichtbare Ablehnung, keine neue Sektion" 'import std.alloc;
import std.string;
import std.ini;
fn R(s: pchar, k: pchar, v: pchar) {
  var d: int64 := ParseString("[s]\na=1\nz=2\n"c);
  var ok: bool := SetString(d, s, k, v);
  if (ok) { if (StrEquals(GetString(d, s, k, "DFLT"), v)) { PrintStr("+"); } else { PrintStr("FALSCH"); } }
  else { PrintStr("-"); }
  if (GetSectionCount(d) != 1 || !StrEquals(GetString(d, "s", "z", "DFLT"), "2")) { PrintStr("!"); }
}
fn main(): int64 {
  R("s", "a", "x:y=z"c); R("s", "a", "\"q\""c); R("s", "a", "x#y"c); R("s", "a", ""c); R("s", "a", "x\\;y"c); R("s", "a", "=x"c);
  PrintStr("\n");
  R("s", "a", "x #y"c); R("s", "a", "p\n[evil]\nk=1"c); R("s", "a", "x;y"c); R("s", "a", " x"c); R("s", "a", "x "c); R("s", "a", "p\r"c);
  R("s", "a\n[evil]", "1"c); R("s", "[evil]", "1"c); R("s", "a=b", "1"c); R("s", "#a", "1"c); R("x]\n[evil", "a", "1"c);
  PrintStr("\n");
  var d: int64 := ParseString("[s]\na=1\n"c);
  var roh: pchar := "a ; b # c\nd\\e"c;
  var e: int64 := alloc(100); var u: int64 := alloc(100);
  EscapeValue(roh, e as pchar);
  SetString(d, "s", "a", e as pchar);
  UnescapeValue(GetString(d, "s", "a", "DFLT"), u as pchar);
  if (StrEquals(u as pchar, roh)) { PrintStr("escape-rundlauf\n"); } else { PrintStr(d as pchar); }
  var g: int64 := alloc(70001); var i: int64 := 0; while (i < 70000) { poke8(g + i, 65); i += 1; } poke8(g + 70000, 0);
  if (!SetString(d, "s", "a", g as pchar)) { PrintStr("zu gross abgelehnt\n"); }
  return 0;
}' "$(printf '++++++\n'; for i in 1 2 3 4 5 6 7 8 9 10 11; do printf 'std.ini: SetString abgelehnt, nicht rundlauffaehig (#3921)\n-'; done; printf '\nescape-rundlauf\nstd.ini: SetString abgelehnt, Dokument wuerde zu gross (#3921)\nzu gross abgelehnt')"

ende
