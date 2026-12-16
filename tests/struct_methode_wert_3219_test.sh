#!/bin/bash
# #3219 — Struct MIT Methode hat Wertsemantik (Init, Zuweisung, Parameter).
#
# Ursache: ein struct mit Methode bekommt Klassenlayout (VMTOFF != -1, Zeiger
# auf Offset 0). cg_typeIstWertStruct und cg_localWertStructBytes lehnten
# jedes Layout mit VMTOFF != -1 ab, also kopierte x86 nie; der IR-Weg
# (_wertStructBytes, grenzt ueber _hasVmt ab) war immer richtig.
#
# Gemessen wird die WIRKUNG: das Original bleibt unveraendert (3), `ref`
# aendert es (50), eine KLASSE bleibt Referenz (99 im Original), Methode
# auf der Kopie rechnet mit der Kopie. Auf x86-64 und (unter qemu) arm64/riscv64.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/w.lyx" <<'LYX'
import std.io;
type Point = struct {
  x: int64;
  fn getX(): int64 { return self.x; }
};
type Kl = class { x: int64; };
fn aendern(p: Point): void { p.x := 999; }
fn ref1(ref p: Point): void { p.x := 50; }
fn mk(v: int64): Point { var t: Point; t.x := v; return t; }
fn klasse(k: Kl): void { k.x := 99; }
fn main(): int64 {
  var p: Point;
  p.x := 3;
  aendern(p);
  PrintLn(IntToStr(p.x));
  var q: Point := p;
  q.x := 99;
  PrintLn(IntToStr(p.x));
  var r: Point;
  r := p;
  r.x := 77;
  PrintLn(IntToStr(p.x));
  PrintLn(IntToStr(r.getX()));
  var m: Point := mk(5);
  var n: Point := m;
  n.x := 6;
  PrintLn(IntToStr(m.getX()));
  ref1(p);
  PrintLn(IntToStr(p.x));
  var k: Kl := new Kl();
  k.x := 1;
  klasse(k);
  PrintLn(IntToStr(k.x));
  return 0;
}
LYX
ERW="3|3|3|77|5|50|99|"

lauf() { # name ziel runner
  local n="$1" z="$2" run="$3" a=
  [ "$z" != x86 ] && a="--target=$z"
  if ! (ulimit -v 8000000; "$LYXC" "$TMP/w.lyx" $a -o "$TMP/w.$z" >"$TMP/c.$z" 2>&1); then bad "$n: Uebersetzung"; return; fi
  local o; o=$(ulimit -v 8000000; $run "$TMP/w.$z" 2>&1 | tr '\n' '|')
  if [ "$o" = "$ERW" ]; then ok "$n"; else bad "$n (erwartet '$ERW', erhalten '$o')"; fi
}
lauf "x86-64" x86 ""
[ -n "$QEMU_ARM64" ] && lauf "arm64 (IR-Weg)" arm64 "$QEMU_ARM64"
[ -n "$QEMU_RISCV64" ] && lauf "riscv64 (IR-Weg)" riscv64 "$QEMU_RISCV64"

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
