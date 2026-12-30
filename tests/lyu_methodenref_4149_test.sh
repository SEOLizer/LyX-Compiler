#!/usr/bin/env bash
# tests/lyu_methodenref_4149_test.sh -- #4149: Methoden- und Funktionswert in
# einer .lyu auf Namen aus einer zweiten .lyu. x86: Absturz (Merkplatz im nicht
# beschreibbaren Objektabbild). arm64/riscv64: --compile-unit brach ab
# ("aus einer .lyu ohne Objektcode").
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle ref a.lyx <<'LYX'
unit a;
pub type CA = class { x: int64; fn g(): int64 { return 7; } virtual fn v(): int64 { return 1; } };
pub fn q(): int64 { return 3; }
LYX
quelle ref b.lyx <<'LYX'
unit b;
import a;
pub fn h(c: CA): int64 { var f := c.v; var g := c.g; var k := q; return f() * 100 + g() * 10 + k() + c.g(); }
pub fn oft(c: CA): int64 { var s: int64 := 0; var i: int64 := 0; while (i < 100) { var g := c.g; s := s + g(); i := i + 1; } return s; }
LYX
quelle ref m.lyx <<'LYX'
import std.io;
import a;
import b;
fn main(): int64 { var c: CA := new CA(); PrintInt(h(c)); PrintInt(oft(c)); return 0; }
LYX
fall ref 180700 "x86_64 arm64 riscv64" "quelle lyu"
ende
