#!/usr/bin/env bash
# tests/std_zahlraender_3987_test.sh — #3987: Int64ToStr/StrToInt64/StrToF64 an den Raendern (korrekt gerundet)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "StrToF64 bitgleich zu Python" 'import std.alloc;
import std.string;
fn F(s: pchar) { var ok: int64 := alloc(8); var v: f64 := StrToF64(s, ok); var m: int64 := alloc(8); pokef64(m, v); PrintInt(peek64(m)); PrintStr(" "); PrintInt(peek64(ok)); PrintStr("\n"); }
fn main(): int64 { F("100000000000000000000"c); F("0.00000000000000001"c); F("0.3333333333333333"c); F("0.5"c); F("1e3"c); F("1.5E-2"c); F("+2.5e+3"c); F("-0.0"c); F("1.7976931348623157e308"c); F("5e-324"c); F("2.2250738585072011e-308"c); F("9007199254740993"c); F("1e23"c); F("123456789.01234567"c); F("0.1"c); F("1e400"c); F("00.00100e3"c); F("7.2057594037927933e16"c); F("1e"c); F("e5"c); F("1.2.3"c); F("."c); F("1x"c); F(""c); return 0; }' "4906019910204099648 1
4352464011485697175 1
4599676419421066581 1
4602678819172646912 1
4652007308841189376 1
4579800533065604792 1
4657715973212602368 1
-9223372036854775808 1
9218868437227405311 1
1 1
4503599627370495 1
4845873199050653696 1
4950912855330343670 1
4728057454347986008 1
4591870180066957722 1
9218868437227405312 1
4607182418800017408 1
4859383997932765184 1
0 0
0 0
0 0
0 0
0 0
0 0"

aus "Ganzzahlraender" 'import std.alloc;
import std.string;
fn I(s: pchar) { var ok: int64 := alloc(8); var v: int64 := StrToInt64(s, ok); var b: int64 := alloc(32); PrintStr(Int64ToStr(v, b)); PrintStr(" "); PrintInt(peek64(ok)); PrintStr("\n"); }
fn main(): int64 {
  I("9223372036854775807"c); I("-9223372036854775808"c); I("9223372036854775808"c); I("-9223372036854775809"c);
  I("99999999999999999999"c); I("0"c); I("1"c); I("-1"c); I("+7"c);
  return 0;
}' "9223372036854775807 1
-9223372036854775808 1
0 0
0 0
0 0
0 1
1 1
-1 1
7 1"

ende
