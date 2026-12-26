#!/usr/bin/env bash
# tests/struct_feld_literal_4098_test.sh -- #4098: Literal aus Structs an ein festes `[N]S` legte die
# Elemente inline ab, gelesen werden Zeiger-Slots: SIGSEGV auf arm64/riscv64 (Initialisierung), auf
# allen Zielen bei Argument, Zuweisung und Rueckgabe.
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
mkdir -p "$TMP/q"
cat > "$TMP/q/u.lyx" <<'EOF2'
unit q.u;
pub type T = struct { a: int64; b: int64; };
pub fn fi(x: [2]T): int64 { return x[1].b * 10 + x[0].a; }
EOF2
cat > "$TMP/p.lyx" <<'EOF2'
import q.u;
type S = struct { a: int64; b: int64; };
type E = struct { a: int64; };
type D = struct { a: int64; b: int64; c: int64; };
type H = struct { a: [2]S; };
type C = class { fn Create(x: [2]S) { PrintLn(x[1].b); } fn m(x: [2]S): int64 { return x[1].b * 10 + x[0].a; } };
fn f(x: [2]S): int64 { return x[1].b * 10 + x[0].a; }
fn g(p: S, q: S): [2]S { return [p, q]; }
var gv: [2]S;
fn main(): int64 {
  var p: S; p.a := 1; p.b := 2; var q: S; q.a := 3; q.b := 4;
  var x: [2]S := [p, q]; PrintLn(x[1].b); x[0].a := 7; PrintLn(x[1].a); PrintLn(p.a); p.a := 9; PrintLn(x[0].a); p.a := 1;
  var s: S[2] := [q, p]; PrintLn(s[0].b);
  var y: [2]S; y := [p, q]; PrintLn(y[1].a);
  PrintLn(f([p, q]));
  var r: [2]S := g(q, p); PrintLn(r[1].b);
  var h: H; h.a := [p, q]; PrintLn(h.a[1].b);
  var i := H { a: [q, p] }; PrintLn(i.a[0].a);
  var c: C := new C([p, q]); PrintLn(c.m([q, p]));
  gv := [p, q]; PrintLn(gv[1].a);
  var e: E; e.a := 5; var e2: E; e2.a := 6; var k: [2]E := [e, e2]; PrintLn(k[1].a);
  var d: D; d.c := 8; var d2: D; d2.c := 9; var l: [2]D := [d, d2]; PrintLn(l[1].c);
  var u: T; u.a := 1; u.b := 2; var v: T; v.a := 3; v.b := 4; PrintLn(fi([u, v]));
  return 0;
}
EOF2
ziele_lauf "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP"
W="4 3 1 7 4 3 41 2 4 3 4 23 3 6 9 41"
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z; rc=\$RC_$z"; o="$(echo $o)"
  [ "$o" = "$W" ] && [ "$rc" = 0 ] && pass "$z: Literale an [N]S" || fail "$z: rc=$rc [$o] $(grep -i error "$TMP/log_$z" | head -2)"
done
# Generische Funktion (alle Ziele); Lambda und fn-Wert (IR -- x86 indiziert einen [N]-Lambdaparameter nicht).
cat > "$TMP/g.lyx" <<'EOF2'
type S = struct { a: int64; b: int64; };
fn gg<T>(t: T, x: [2]S): int64 { return x[1].b; }
fn main(): int64 { var p: S; var q: S; p.b := 2; q.b := 4; PrintLn(gg<int64>(1, [p, q])); return 0; }
EOF2
cat > "$TMP/l.lyx" <<'EOF2'
type S = struct { a: int64; b: int64; };
fn main(): int64 {
  var p: S; var q: S; p.b := 2; q.b := 4;
  var l := fn(x: [2]S): int64 { return x[1].b; }; PrintLn(l([p, q]));
  var m: fn([2]S): int64 := l; PrintLn(m([q, p]));
  var c: closure([2]S): int64 := fn(x: [2]S): int64 { return x[0].b; }; PrintLn(c([p, q]));
  return 0;
}
EOF2
ziele_lauf "$TMP/g.lyx" --std-path="$ROOT"
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z; rc=\$RC_$z"
  [ "$o" = 4 ] && [ "$rc" = 0 ] && pass "$z: generisch" || fail "$z: generisch rc=$rc [$o]"
done
ziele_lauf "$TMP/l.lyx" --std-path="$ROOT"
for z in arm64 riscv64; do
  eval "o=\$OUT_$z; rc=\$RC_$z"; o="$(echo $o)"
  [ "$o" = "4 2 2" ] && [ "$rc" = 0 ] && pass "$z: Lambda" || fail "$z: Lambda rc=$rc [$o]"
done
if [ "$FAIL" -eq 0 ]; then echo "ALL PASS"; else echo "$FAIL FAIL"; exit 1; fi
