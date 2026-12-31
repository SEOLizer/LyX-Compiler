#!/usr/bin/env bash
# tests/klasse_struct_feld_4149_test.sh -- #4149: eine methodenlose Klasse mit
# Struct-Feld, dessen Struct eine Methode hat, legte das Feld als ZEIGER an (x86,
# Absturz); und `var g: K[] := [new K()]` auf Modulebene kannte den Elementtyp
# nicht (#2134) bzw. liess kein push zu.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle feld k.lyx <<'LYX'
unit k;
pub type C = class { p: P; k: int64; };
pub type P = struct { h: H; fn z(): int64 { return 1; } };
pub type H = struct { a: int64; b: int64; fn get(): int64 { return self.a; } };
LYX
quelle feld m.lyx <<'LYX'
import k;
fn main(): int64 {
  var c: C := new C();
  c.p.h.a := 5; c.p.h.b := 2; c.k := 3;
  PrintInt(c.p.h.get() * 1000 + c.p.h.b * 100 + c.k * 10 + c.p.z());
  return 0;
}
LYX
fall feld 5231 "x86_64 arm64 riscv64" "quelle lyu"
quelle global k.lyx <<'LYX'
unit k;
pub type K = class { v: int64; fn get(): int64 { return self.v; } };
pub type L = class { v: int64; };
pub var g: K[] := [new K(), new K()];
pub var h: L[] := [new L()];
pub fn lauf(): int64 {
  g[1].v := 3; h[0].v := 1;
  var a: int64 := g[1].get() + g[0].v + len(g) + h[0].v;
  push(g, new K()); g[2].v := 4;
  push(h, new L()); h[1].v := 2;
  return a * 1000 + (g[2].get() + len(g)) * 10 + h[1].v + h[0].v;
}
LYX
quelle global m.lyx <<'LYX'
import k;
fn main(): int64 { PrintInt(lauf()); return 0; }
LYX
fall global 6073 "x86_64 arm64 riscv64" "quelle lyu"
ende
