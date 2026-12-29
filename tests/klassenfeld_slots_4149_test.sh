#!/usr/bin/env bash
# tests/klassenfeld_slots_4149_test.sh -- #4149: `[N]Klasse` (methodenlos) als
# Feld oder Modulvariable bekam auf arm64/riscv64 keine Objekte in die Slots,
# `a[0].v := 4` schrieb nach 0 (SIGSEGV). Wege: `new`, `var h: H;` ohne new,
# geerbtes Feld, Element mit eigenem [N]-Feld, Modul-Array, Struct-Modulvariable (IR).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle slots m.lyx <<'LYX'
type F = class { n: int64; m: int64; };
type E = class { v: int64; w: int64; f: [2]F; };
type H = class { a: [3]E; z: int64; };
type D = class extends H { b: [2]F; };
var g: [2]E;
var g1: [2]F;
fn main(): int64 {
  var h: H := new H(); h.z := 9;
  h.a[0].v := 1; h.a[2].w := 2; h.a[1].f[1].n := 3;
  PrintInt(h.a[0].v); PrintInt(h.a[2].w); PrintInt(h.a[1].f[1].n); PrintInt(h.z);
  var d: D := new D(); d.a[1].v := 4; d.b[1].m := 5; PrintInt(d.a[1].v); PrintInt(d.b[1].m);
  var k: H; k.a[0].v := 6; PrintInt(k.a[0].v);
  g[1].v := 7; PrintInt(g[1].v);
  g1[0].n := 5; PrintInt(g1[0].n);
  return 0;
}
LYX
fall slots 123945675
# Nur IR-Ziele: x86 belegt Klassen-Slots in Modul-Elementen und
# Struct-Modulvariablen noch nicht (eigener Befund, nicht Teil von #4149).
quelle tief m.lyx <<'LYX'
type F = class { n: int64; m: int64; };
type E = class { v: int64; w: int64; f: [2]F; };
type S = struct { a: [2]F; };
var g: [2]E;
var gs: S;
fn main(): int64 {
  g[0].f[0].m := 8; PrintInt(g[0].f[0].m);
  gs.a[1].n := 2; PrintInt(gs.a[1].n);
  return 0;
}
LYX
fall tief 82 "arm64 riscv64"
ende
