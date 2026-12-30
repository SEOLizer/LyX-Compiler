#!/usr/bin/env bash
# tests/is_und_4149_test.sh -- #4149: auf den IR-Zielen faltete der Optimierer
# das Ergebnis von `is` (erst 0, dann 1 geschrieben) zu 0, sobald es mit einer
# zweiten Konstante verknuepft wurde: `(a is A) && !(a is B)` war false, und
# `!(a is A)` auf ein A war true.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle is m.lyx <<'LYX'
type CA = class { x: int64; virtual fn v(): int64 { return 1; } };
type CB = class extends CA { override fn v(): int64 { return 2; } };
fn main(): int64 {
  var a: CA := new CA(); var b: CA := new CB();
  PrintInt((a is CA) && !(a is CB));
  PrintInt(!(a is CA));
  PrintInt(!(b is CB));
  PrintInt((a is CB) || !(b is CB));
  if ((a is CA) && !(a is CB)) { PrintInt(1); } else { PrintInt(0); }
  return 0;
}
LYX
fall is 10001
ende
