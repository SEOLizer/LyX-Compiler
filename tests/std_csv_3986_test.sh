#!/usr/bin/env bash
# tests/std_csv_3986_test.sh — #3986: std.csv zitierte Felder mit Trenner TAB/Leerzeichen, Muell hinter dem Zitat, Float-Rundlauf
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Trenner und Zitate" 'import std.alloc;
import std.string;
import std.fs;
import std.csv;
fn D(txt: pchar, sep: int64) {
  WriteFile("in.csv", txt, StrLen(txt));
  var t: int64 := CsvOpen("in.csv", sep, 34, 0, false);
  if (t == 0) { PrintStr("E"); PrintInt(CsvError() == CSV_E_QUOTE); PrintStr("\n"); return; }
  var r: int64 := 0;
  while (r < CsvRowCount(t)) {
    var c: int64 := 0;
    while (c < CsvRowFieldCount(t, r)) { PrintStr("["); PrintStr(CsvField(t, r, c)); PrintStr("]"); c += 1; }
    PrintStr("|");
    r += 1;
  }
  PrintStr("\n");
  CsvFree(t);
}
fn main(): int64 {
  D("\"a\"\tb\tc"c, 9); D("\"a\"  \t\t\"c\""c, 9); D("\"a\" \"b\""c, 32); D("\"a\"  b"c, CSV_SEP_WHITESPACE); D("\"a\"\t\"b\"  \nx y"c, CSV_SEP_WHITESPACE);
  D("\"a\"  ,b\r\n\"c\",\"d\"  \ne,f"c, 44); D("\"a\";\"b;c\""c, 59);
  D("\"a\"x,b"c, 44); D("\"a\" x,b"c, 44); D("\"a\"b"c, CSV_SEP_WHITESPACE); D("\"a\"\"b\",c"c, 44);
  return 0;
}' '[a][b][c]|
[a][][c]|
[a][b]|
[a][b]|
[a][b]|[x][y]|
[a][b]|[c][d]|[e][f]|
[a][b;c]|
E1
E1
E1
[a"b][c]|'

aus "CsvWriteFloat -> CsvFloat, CsvInt Ueberlauf" 'import std.alloc;
import std.string;
import std.fs;
import std.csv;
fn R(bits: int64, dez: int64) {
  var w: int64 := CsvWriterNew(44, 34, false);
  var m: int64 := alloc(8); poke64(m, bits);
  CsvWriteFloat(w, peekf64(m), dez); CsvEndRow(w);
  WriteFile("f.csv", CsvWriterData(w) as pchar, CsvWriterLen(w));
  var t: int64 := CsvOpen("f.csv", 44, 34, 0, false);
  var ok: int64 := alloc(8);
  pokef64(m, CsvFloat(t, 0, 0, ok));
  if (peek64(ok) == 1 && peek64(m) == bits) { PrintStr("+"); } else { PrintStr("-"); PrintStr(CsvWriterData(w) as pchar); }
}
fn main(): int64 {
  R(0, 2); R(4906019910204099648, 2); R(4906019910204099648 | (1 << 63), 2); R(9218378953502702454, 2); R(9218378953502702454 | (1 << 63), 2); PrintStr("\n");
  WriteFile("i.csv", "99999999999999999999,12\n"c, 24);
  var u: int64 := CsvOpen("i.csv", 44, 34, 0, false);
  var ok: int64 := alloc(8);
  CsvInt(u, 0, 0, ok); PrintInt(peek64(ok)); PrintInt(CsvInt(u, 0, 1, ok)); PrintInt(peek64(ok)); PrintStr("\n");
  return 0;
}' '+++++
0121'

ende
