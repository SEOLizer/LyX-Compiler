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

# Gleichnamige Modul-Arrays zweier Units und ein Local `feld`: jedes seinen Typ.
quelle k u1.lyx <<'LYX'
unit u1;
type P = struct { c: int64; d: int64; };
var feld: [4]P;
pub fn l1(): int64 { feld[3].c := 1; feld[3].d := 2; var x := feld[3]; return x.c; }
LYX
quelle k u2.lyx <<'LYX'
unit u2;
type Q = struct { d: int64; c: int64; };
var feld: [4]Q;
pub fn l2(): int64 { feld[3].c := 3; feld[3].d := 4; var x := feld[3]; return x.c; }
LYX
quelle k m.lyx <<'LYX'
import std.io;
import u1;
import u2;
type R = struct { a: int64; b: int64; c: int64; };
fn main(): int64 { PrintInt(l1()); PrintInt(l2()); var feld: [4]R; feld[3].c := 6; var y := feld[3]; PrintInt(y.c); return 0; }
LYX
fall k 136
quelle j u1.lyx < "$TMP/k/u1.lyx"; quelle j u2.lyx < "$TMP/k/u2.lyx"
sed 's/^import u1;$/import uX;/; s/^import u2;$/import u1;/; s/^import uX;$/import u2;/' "$TMP/k/m.lyx" | quelle j m.lyx
fall j 136
ende
