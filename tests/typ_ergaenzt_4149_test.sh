#!/usr/bin/env bash
# tests/typ_ergaenzt_4149_test.sh -- #4149: `var k := new K()` auf Modulebene und
# `var q := a[i]` ohne Typangabe meldeten beim Feldzugriff #2134. Ohne Typ muss
# dasselbe herauskommen wie mit (ein Struct wird kopiert).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle typ a.lyx <<'LYX'
unit a;
pub type P = struct { c: int64; d: int64; };
pub type K = class { v: int64; w: int64; };
pub fn mkP(): P { var p: P; p.c := 3; return p; }
var uk := new K();
var um := mkP();
pub fn innen(): int64 { uk.v := 2; return uk.v * 10 + um.c; }
LYX
quelle typ m.lyx <<'LYX'
import std.io;
import a;
type H = class { a: [4]P; b: array[P]; };
var k := new K();
var q := mkP();
var k2 := k;
var feld: [4]P;
var e := feld[2];
fn main(): int64 {
  k.v := 5; PrintInt(k2.v); PrintInt(q.c); PrintInt(e.c);
  var a: [4]P; a[3].c := 9; var x := a[3]; x.c := 1; PrintInt(x.c); PrintInt(a[3].c);
  var h: H := new H(); h.a[1].c := 7; var y := h.a[1]; PrintInt(y.c);
  h.b := [mkP()]; var z := h.b[0]; PrintInt(z.c);
  PrintInt(innen());
  return 0;
}
LYX
fall typ 530197323 "x86_64 arm64 riscv64" "quelle lyu"
# `var x := feld[i]` im Rumpf einer als Quelle importierten Unit, feld = Modulvariable.
quelle modul u.lyx <<'LYX'
unit u;
type P = struct { c: int64; d: int64; };
var feld: [4]P;
pub fn lauf(): int64 { feld[3].c := 9; var x := feld[3]; x.c := x.c - 1; return x.c * 10 + feld[3].c; }
LYX
quelle modul m.lyx <<'LYX'
import std.io;
import u;
fn main(): int64 { PrintInt(lauf()); return 0; }
LYX
fall modul 89 "x86_64 arm64 riscv64" "quelle lyu"

ende
