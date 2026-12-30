#!/usr/bin/env bash
# tests/lyu_struct_array_4149_test.sh -- #4149: ein `[N]Struct` als Modulvariable
# einer .lyu (x86, Objektabbild) hatte keine beschreibbaren Elemente: der erste
# Schreibzugriff stuerzte ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle arr k.lyx <<'LYX'
unit k;
type P = struct { c: int64; d: int64; };
var a: [4]P;
pub var b: [2]P;
var z: [2][2]P;
pub fn f(): int64 { a[3].c := 9; a[0].d := 1; var q: P := a[3]; b[1].c := 2; z[1][1].c := 3; return q.c * 1000 + a[0].d * 100 + b[1].c * 10 + z[1][1].c; }
LYX
quelle arr m.lyx <<'LYX'
import k;
fn main(): int64 { PrintInt(f()); return 0; }
LYX
fall arr 9123 "x86_64 arm64 riscv64" "quelle lyu"
ende
