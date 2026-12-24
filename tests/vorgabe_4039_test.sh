#!/usr/bin/env bash
# tests/vorgabe_4039_test.sh -- #4039: benannte Argumente und Vorgabewerte an
# Methoden, Konstruktoren, `Klasse.M()`, `super.M()` und in Unit-Ruempfen, auf
# x86-64, arm64 und riscv64. Gemessen werden die Werte.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
pruefe() { # name, erwartet
  local z o
  for z in x86 arm64 riscv64; do
    eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$2" ] && pass "$z: $1" || fail "$z: $1 [$o] $(grep -iE 'error|lyxc:' "$TMP/log_$z" | head -2)"
  done
}

cat > "$TMP/l.lyx" <<'LYX'
type I = interface { fn m(a: int64, b: int64 = 2); };
type C = class implements I {
  fn Create(a: int64, b: int64 = 8) { PrintLn(a * 10 + b); }
  fn m(a: int64, b: int64 = 9) { PrintLn(a * 10 + b); }
  static fn st(a: int64, b: int64 = 5) { PrintLn(a * 10 + b); }
  fn s() { self.m(1); }
  fn luecke(a: int64 = 3, b: int64 = 4) { PrintLn(a * 10 + b); }
  fn t(a: int64 = 1, s: pchar = "d", x: f64 = 1.5) { PrintLn(a); PrintLn(s); PrintLn(x); }
  fn big(a: int64, b: int64 = 2, c: int64 = 3, d: int64 = 4, e: int64 = 5, f: int64 = 6, g: int64 = 7, h: int64 = 8) { PrintLn(a*10000000+b*1000000+c*100000+d*10000+e*1000+f*100+g*10+h); }
};
type D = class extends C { fn Create() { super.Create(2); } fn m(a: int64, b: int64 = 1) { super.m(a); } };
type E = class { fn Create(a: int64 = 2, b: int64 = 3) { PrintLn(a * 10 + b); } };
fn run(i: I) { i.m(4); }
fn main(): int64 {
  var k: C := new C(1);
  var e: D := new D();
  k.m(1); k.s(); C.st(2); e.m(3); e.s(); run(k);
  k.luecke(); k.luecke(9); k.luecke(b: 3); k.luecke(b: 7, a: 1);
  k.t(s: "q"c); k.t(x: 4, a: 9); k.big(h: 1, a: 9);
  var n: E := new E(b: 7);
  var o: E := new E();
  return 0;
}
LYX
ziele_lauf "$TMP/l.lyx" --std-path="$ROOT"
pruefe "eigene Datei" "18 28 19 19 25 39 19 42 34 94 33 17 1 q 1.500000 9 d 4.000000 92345671 27 23"

cat > "$TMP/uv.lyx" <<'LYX'
unit uv;
pub type U = class {
  fn Create(a: int64, b: int64 = 8) { PrintLn(a * 10 + b); }
  fn m(a: int64, b: int64 = 6, c: f64 = 2.5) { PrintLn(a * 10 + b); PrintLn(c); }
  static fn st(a: int64 = 1, b: int64 = 5) { PrintLn(a * 10 + b); }
};
fn fr(a: int64, b: int64) { PrintLn(a * 10 + b); }
pub fn drin() {
  fr(b: 2, a: 1);
  var u: U := new U(b: 2, a: 1); u.m(c: 7, a: 4, b: 6); U.st(b: 9, a: 1);
  var v: U := new U(5); v.m(2); U.st();
}
LYX
cat > "$TMP/g.lyx" <<'LYX'
import uv;
type S = class extends U { fn Create() { super.Create(b: 4, a: 3); } };
fn main(): int64 {
  drin();
  var u: U := new U(1); u.m(1); U.st(2);
  var s: S := new S(); s.m(3, 4, 5);
  return 0;
}
LYX
ziele_lauf "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP"
pruefe "Unit-Rumpf und importierte Klasse" "12 12 46 7.000000 19 58 26 2.500000 15 18 16 2.500000 25 34 34 5.000000"

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
