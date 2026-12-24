#!/usr/bin/env bash
# tests/std_json_schluessel_4006_test.sh — #4006: JsonParse eines Objekts nicht quadratisch; Doppelschluessel bleiben Fehler (Frist statt Zeitvergleich: linear <1 s, quadratisch Minuten)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

AUS_FRIST=40
aus "160000 Schluessel in der Frist, Doppelte ueber der Hashschwelle" 'import std.alloc;
import std.string;
import std.json;
var b: int64;
var w: int64;
fn C(c: int64) { poke8(b + w, c); w += 1; }
fn S(s: pchar) { var i: int64 := 0; while (StrCharAt(s, i) != 0) { C(StrCharAt(s, i)); i += 1; } }
// "kXXXXXX":1
fn K(i: int64) { C(34); C(107); var j: int64 := 0; while (j < 6) { C(97 + i % 26); i := i / 26; j += 1; } C(34); C(58); C(49); }
fn Obj(n: int64) { C(123); var i: int64 := 0; while (i < n) { if (i > 0) { C(44); } K(i); i += 1; } }
fn P() { poke8(b + w, 0); var h: int64 := JsonParse(b as pchar, w); PrintInt(JsonOk(h)); PrintStr("/"); PrintInt(JsonErrCode(h));
  if (JsonOk(h) != 0) { PrintStr("/"); PrintInt(JsonCount(h, 0)); } PrintStr(" "); JsonFree(h); w := 0; }
fn main(): int64 {
  b := alloc(4000000); w := 0;
  Obj(160000); C(125); P();
  Obj(100); C(44); K(0); C(125); P();
  Obj(100); C(44); K(99); C(125); P();
  Obj(5000); C(44); K(2500); C(125); P();
  Obj(32); C(44); K(31); C(125); P();
  Obj(100); S(",\"\\u006baaaaaa\":1}"c); P();
  Obj(100); S(",\"x\":"c); Obj(100); C(125); S(",\"y\":"c); Obj(100); C(125); C(125); P();
  Obj(100); S(",\"x\":"c); Obj(100); C(44); K(5); C(125); C(125); P();
  Obj(100); S(",\"x\":"c); Obj(100); C(125); C(44); K(5); C(125); P();
  Obj(1000); S(",oops}"c); P();
  PrintStr("\n"); return 0;
}' "1/0/160000 0/8 0/8 0/8 0/8 0/8 1/0/102 0/8 0/8 0/1 "

ende
