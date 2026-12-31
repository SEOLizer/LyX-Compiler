#!/usr/bin/env bash
# tests/kurzes_literal_4148_test.sh -- #4148: `[8]int64 := [1, 2]` belegte auf den
# IR-Zielen nur zwei Plaetze (a[7] := 99 ueberschrieb den Nachbarn) und len()
# wich von x86 ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle kurz m.lyx <<'LYX'
import std.io;
var g: [8]int64 := [1, 2];
var h: [4]int64 := [5, 5, 5, 5];
fn f(a: array[int64]): int64 { return len(a); }
fn main(): int64 {
  var a: [8]int64 := [1, 2];
  var b: [4]int64 := [5, 5, 5, 5];
  a[7] := 99; g[7] := 99;
  var c: [4]int64 := [5, 5, 5, 5];
  PrintInt(b[0] + b[1] + b[2] + b[3]); PrintInt(h[0] + h[1] + h[2] + h[3]);
  PrintInt(c[0] + c[1] + c[2] + c[3]); PrintInt(a[7]); PrintInt(a[5]); PrintInt(g[7]);
  PrintInt(len(a)); PrintInt(f(a)); PrintInt(len(g)); PrintInt(len(b));
  return 0;
}
LYX
fall kurz 202020990992284 "x86_64 arm64 riscv64" "quelle"
quelle ret m.lyx <<'LYX'
import std.io;
fn mk(): [8]int64 { return [1, 2]; }
fn main(): int64 {
  var r: [8]int64 := mk();
  var c: [4]int64 := [5, 5, 5, 5];
  r[7] := 99;
  PrintInt(c[0] + c[1] + c[2] + c[3]); PrintInt(r[7]);
  var k: int64 := 0; var s: int64 := 0;
  while (k < 3) { var a: [8]int64 := [1, 2]; s := s + a[0] + a[1] + a[5]; a[5] := 7; k := k + 1; }
  PrintInt(s);
  return 0;
}
LYX
fall ret 20999 "x86_64 arm64 riscv64" "quelle"
# Der Name `m` hat in einer Funktion ein kurzes Literal, in der anderen ist er 2D.
quelle zwei m.lyx <<'LYX'
import std.io;
fn a(): int64 { var m: [4]int64 := [1]; return len(m); }
fn b(): int64 { var m: [2][3]int64; return len(m); }
fn main(): int64 { PrintInt(a()); PrintInt(b()); return 0; }
LYX
fall zwei 12 "x86_64 arm64 riscv64" "quelle"
ende
