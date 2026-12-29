#!/usr/bin/env bash
# tests/private_gleichname_4152_test.sh — #4152.
#
# Zwei Units mit privaten Funktionen gleichen Namens: der Aufruf traf die
# richtige Funktion, der AUSDRUCK wurde aber nach dem Rueckgabe- bzw.
# Parametertyp der fremden getypt (x86: Segfault bei pchar-Verkettung,
# arm64/riscv64: Ausgabeart und int->f64 falsch, sema: falsche Ablehnung).
# Darum: beide Importreihenfolgen, alle Ziele, und die AUSGABE zaehlt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/ua.lyx" <<'E'
unit ua;
type S = struct { a: int64; b: int64; };
fn _x(): S { var s: S; s.a := 3; s.b := 4; return s; }
fn mk(): int64 { return 8; }
pub fn UaExtra() { var v := _x(); PrintLn(v.a + v.b); var y := mk(); PrintLn(y); }
fn _same(n: int64): bool { return n == 1; }
fn _num(n: int64): int64 { return n + 1; }
fn _obj(): int64 { return 7; }
fn _tup(): (int64, int64) { return (1, 2); }
fn _par(x: int64): int64 { return x * 2; }
fn mainpriv(): int64 { return 5; }
pub fn pubfirst(): int64 { return 40; }
pub fn g(n: int64): int64 { return n + 1; }
pub fn k(x: f64): f64 { return x * 2.0; }
pub fn UaUse(): int64 {
  var r: int64 := 0;
  if (_same(1)) { r := 1; }
  var a, b := _tup();
  return r + _num(1) + _obj() + a + b + _par(3) + mainpriv();
}
E
cat > "$TMP/ub.lyx" <<'E'
unit ub;
import std.string;
type KB = class { w: f64; fn Get(): int64 { return 11; } };
type F = fn(int64): int64;
fn twice(a: int64): int64 { return a * 2; }
fn _x(n: int64) { PrintLn(n); }
fn _same(s: pchar): pchar { return s; }
fn _num(n: int64): f64 { return 1.5; }
fn _obj(): KB { return new KB(); }
fn _tup(): (f64, f64) { return (1.5, 2.5); }
fn _par(x: f64): f64 { return x * 2.0; }
fn pubfirst(): pchar { return "priv"; }
fn g(s: pchar): pchar { return s; }
fn k(x: int64): int64 { return x; }
fn mk(): F { return twice; }
pub fn UbUse() {
  _x(6);
  PrintLn("left-" + _same("right"));
  PrintLn(_num(1) + 1.0);
  PrintLn(_obj().Get());
  var a, b := _tup();
  PrintLn(a + b);
  PrintLn(_par(3));
  PrintLn(pubfirst() + "!");
  PrintLn(g("s"));
  PrintLn(k(9));
  var f := mk();
  PrintLn(f(21));
}
E
kopf() { printf 'import std.string;\nimport %s;\nimport %s;\n' "$1" "$2"; }
rumpf() { cat <<'E'
fn mainpriv(): pchar { return "main"; }
fn main(argc: int64, argv: int64): int64 {
  PrintLn(UaUse());
  UaExtra();
  UbUse();
  PrintLn(pubfirst() + 2);
  PrintLn("x-" + mainpriv());
  PrintLn(g(4));
  PrintLn(k(2));
  return 0;
}
E
}
{ kopf ua ub; rumpf; } > "$TMP/ab.lyx"
{ kopf ub ua; rumpf; } > "$TMP/ba.lyx"
SOLL="24 7 8 6 left-right 2.500000 11 4.000000 6.000000 priv! s 9 42 42 x-main 5 4.000000 "

. "$ROOT/tests/lib/qemu.sh"
for t in x86_64 arm64 riscv64; do
  case $t in x86_64) Q=; Z=;; arm64) Q=${QEMU_ARM64:-fehlt_arm64}; Z=--target=$t;; riscv64) Q=${QEMU_RISCV64:-fehlt_riscv64}; Z=--target=$t;; esac
  if [ -n "$Q" ] && ! command -v $Q >/dev/null; then echo "SKIP $t: $Q fehlt"; continue; fi
  for m in ab ba; do
    if ! "$LYXC" "$TMP/$m.lyx" --std-path="$ROOT" -I "$TMP" $Z -o "$TMP/$m.$t" >"$TMP/log" 2>&1; then
      no "$t $m" "uebersetzt nicht: $(grep -m1 -i '^lyxc:\|^error\|^sema' "$TMP/log")"; continue
    fi
    ist="$(cd "$TMP" && ulimit -c 0 && $Q ./$m.$t 2>&1 | tr '\n' ' ')"
    [ "$ist" = "$SOLL" ] && ok "$t $m" || no "$t $m" "'$ist'"
  done
done
echo "=== $PASS PASS, $FAIL FAIL ==="
[ $FAIL -eq 0 ]
