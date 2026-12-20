#!/usr/bin/env bash
# tests/klassen_inline_3591_test.sh -- #3591: methodlose Klasse ueber 8 Byte im dynamischen
# Array liegt inline (x86, arm64, riscv64 gleich). Gemessen wird der WERT nach
# Rueckgabe (`return arr[0]`), nach Argument (`f(arr[i])`), nach Folgeallokationen,
# bei globalem array<K> (#3433), bei `new K[n]` und bei Zuweisung in den Slot
# (`arr[0] := n` kopiert, Aenderung von n danach wirkt nicht). Vor dem Angleichen
# lieferte arm64/riscv64 `0` fuer den Ruecklauf (HEAD-Compiler, gemessen).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
ERWARTET="5
6
7
0
9
1
5
40"
ERWARTET_FLD="2
4
6
0
8
2201
13"

cat > "$TMP/esc.lyx" <<'LYX'
type K = class { a: int64; b: int64; c: int64; d: int64; };
var glob: array<K>;

fn mk(v: int64): K {
  var arr: array<K>;
  var k: K := new K();
  k.a := v;
  k.d := v + 1;
  push(arr, k);
  dispose k;
  return arr[0];
}
fn take(k: K): int64 { return k.a; }
fn g(v: int64): int64 {
  var arr: array<K>;
  var k: K := new K();
  k.a := v;
  push(arr, k);
  dispose k;
  return take(arr[0]);
}
fn rd(a: K[]): int64 { return a[1].d; }
fn churn(): int64 {
  var s: int64 := 0;
  var i: int64 := 0;
  while (i < 50) {
    var t: K := new K();
    t.a := 12345;
    s += t.a;
    dispose t;
    i += 1;
  }
  return s;
}
fn ass(): int64 {
  var arr: array<K>;
  var k: K := new K();
  k.a := 3;
  push(arr, k);
  var n: K := new K();
  n.a := 40;
  arr[0] := n;
  n.a := 77;
  dispose k;
  return arr[0].a;
}
fn main(): int64 {
  var m: K := mk(5);
  var c1: int64 := churn();
  PrintLn(m.a);
  PrintLn(m.d);
  PrintLn(g(7));
  var c2: int64 := churn();
  PrintLn(c2 - c1);
  var arr: K[] := new K[3];
  arr[1].d := 9;
  PrintLn(rd(arr));
  push(glob, m);
  PrintLn(len(glob));
  PrintLn(glob[0].a);
  PrintLn(ass());
  return 0;
}
LYX

cat > "$TMP/fld.lyx" <<'LYX'
type K = class { a: int64; b: int64; c: int64; d: int64; };
type H = class { arr: K[]; n: int64; };
var gl: array<K>;

fn par(a: K[]): int64 { return a[1].d + a[0].a; }
fn fill(h: H): int64 {
  var k: K := new K();
  k.a := 4;
  push(h.arr, k);
  k.a := 6;
  push(h.arr, k);
  return len(h.arr);
}
fn popit(): int64 {
  var arr: array<K>;
  var k: K := new K();
  k.a := 21;
  push(arr, k);
  var q: K := new K();
  q.a := 22;
  push(arr, q);
  var r: K := pop(arr);
  return r.a * 100 + len(arr);
}
fn main(): int64 {
  var h: H := new H();
  var c: int64 := fill(h);
  PrintLn(c);
  PrintLn(h.arr[0].a);
  PrintLn(h.arr[1].a);
  var arr: K[] := new K[2];
  arr[0].d := 3;
  arr[1].a := 5;
  PrintLn(par(arr));
  var g: K := new K();
  g.a := 8;
  push(gl, g);
  g.a := 9;
  PrintLn(gl[0].a);
  PrintLn(popit());
  var w: K := new K();
  w.a := 13;
  arr[0] := w;
  w.a := 14;
  PrintLn(arr[0].a);
  return 0;
}
LYX

for prog in esc fld; do
  case $prog in esc) ERW="$ERWARTET"; BESCHR="Rueckgabe, Argument, global, new, Zuweisung";; fld) ERW="$ERWARTET_FLD"; BESCHR="Feld obj.arr, Parameter, pop, global, Zuweisung";; esac
  for ziel in x86 arm64 riscv64; do
    case "$ziel" in x86) emu=""; tf="--target=x86_64";; arm64) emu="$QEMU_ARM64"; tf="--target=arm64";; riscv64) emu="$QEMU_RISCV64"; tf="--target=riscv64";; esac
    [ "$ziel" = x86 ] || [ -n "$emu" ] || { echo "HINWEIS: kein Emulator fuer $ziel, uebersprungen"; continue; }
    if "$LYXC" --std-path="$ROOT" $tf "$TMP/$prog.lyx" -o "$TMP/$prog.$ziel" >"$TMP/log.$prog.$ziel" 2>&1; then
      out="$(timeout 300 $emu "$TMP/$prog.$ziel" 2>&1)"; rc=$?
      if [ "$rc" -eq 0 ] && [ "$out" = "$ERW" ]; then ok "$ziel: $prog: $BESCHR wie erwartet"
      else nok "$ziel: $prog: rc=$rc Ausgabe '$(echo $out)' erwartet '$(echo $ERW)'"; fi
    else nok "$ziel: $prog: Probe baut nicht: $(grep -m1 -i error "$TMP/log.$prog.$ziel")"; fi
  done
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
