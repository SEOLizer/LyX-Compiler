#!/usr/bin/env bash
# tests/array_literal_klasse_4149_test.sh -- #4149: `K[] := [new K()]` mit
# methodenloser Klasse liegt inline. x86: als Modulvariable lagen Zeiger im
# Block (#2134 bzw. Absturz bei `d[0] := k`). arm64/riscv64: mit K aus einer
# Quell-Unit legte das Literal den Zeiger in den Platz (Muellwerte).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle lit a.lyx <<'LYX'
unit a;
pub type K = class { v: int64; w: int64; };
LYX
quelle lit m.lyx <<'LYX'
import std.io;
import a;
type L = class { v: int64; w: int64; };
var g: L[] := [new L()];
var gk: K[] := [new K()];
fn main(): int64 {
  var l: L := new L(); l.v := 7; g[0] := l; l.v := 2; PrintInt(g[0].v);
  push(g, l); PrintInt(len(g)); PrintInt(g[1].v);
  var k0: K := new K(); k0.v := 5;
  var d: K[] := [k0]; k0.v := 1; PrintInt(d[0].v);
  var e: K[] := [new K(), new K()]; e[1].w := 4; PrintInt(e[0].v); PrintInt(e[1].w);
  gk[0].v := 3; PrintInt(gk[0].v);
  return 0;
}
LYX
fall lit 7225043 "x86_64 arm64 riscv64" "quelle lyu"
ende
