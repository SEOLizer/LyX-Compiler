#!/usr/bin/env bash
# tests/f64_ganz_4019_test.sh -- #4019: Ganzzahl an ein f64-Ziel. Modulebene,
# Array-Literal, Methoden importierter Klassen und `^T` aus einer Tupelrueckgabe.
# Gemessen werden WERTE auf x86-64, arm64 und riscv64. Vorher: 0.000000.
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
pruefe() { # name, erwartet (aus $TMP/g.lyx)
  ziele_lauf "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP"
  local z o
  for z in x86 arm64 riscv64; do
    eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$2" ] && pass "$z: $1" || fail "$z: $1 -- [$o] statt [$2] $(eval "cat $TMP/log_$z" | grep -i error | head -2)"
  done
}
mkdir -p "$TMP/u"
printf 'unit u.n;\npub type K = class { fn m(x: f64, y: f64) { PrintLn(x); PrintLn(y); } };\n' > "$TMP/u/n.lyx"
printf 'import u.n;\nfn main(): int64 { var k: K := new K(); k.m(3, y: 2.5); k.m(x: 2.5, y: 3); return 0; }\n' > "$TMP/g.lyx"
pruefe "benannte Argumente an importierte Methode" "3.000000 2.500000 2.500000 3.000000"
printf 'fn main(): int64 { var fs: [2]f64 := [3, 4]; var a: f64 := fs[1]; PrintLn(a); PrintLn(fs[0]); return 0; }\n' > "$TMP/g.lyx"
pruefe "Array-Literal im Rahmen" "4.000000 3.000000"
cat > "$TMP/g.lyx" <<'EOF'
type F = f64;
con N: int64 := 4;
var g: f64 := 3;
var h: F := -3;
var i: f64 := N;
var j: f64 := 1+2;
var f: f32 := 3;
con C: f64 := 3;
var xs: [2]f64 := [3, 4];
fn main(): int64 {
  var a: f64 := g; PrintLn(a); a := h; PrintLn(a); a := i; PrintLn(a); a := j; PrintLn(a); a := f as f64; PrintLn(a);
  a := C; PrintLn(a); a := xs[1]; PrintLn(a); a := late; PrintLn(a);
  var ys: [2]f64 := [6, 7]; a := ys[1]; PrintLn(a); ys := [8, 9]; a := ys[0]; PrintLn(a);
  return 0;
}
var late: f64 := 5;
EOF
pruefe "Modulebene, Konstante, Array-Literal" "3.000000 -3.000000 4.000000 3.000000 3.000000 3.000000 4.000000 5.000000 7.000000 8.000000"

mkdir -p "$TMP/u"
cat > "$TMP/u/k4019.lyx" <<'EOF'
unit u.k4019;
pub type I = interface { fn m(x: f64); };
pub type K = class implements I { v: int64; fn Create(x: f64) { PrintLn(x); } fn m(x: f64) { PrintLn(x); }
  virtual fn show(x: f64) { PrintLn(x); } fn stat(x: f64) { PrintLn(x); } };
EOF
cat > "$TMP/g.lyx" <<'EOF'
import u.k4019;
type D = class extends K { fn Create() { } override fn show(x: f64) { PrintLn(x); } fn t() { super.show(4); self.show(5); } };
fn main(): int64 { var k: K := new K(2); k.show(3); var d: K := new D(); d.show(6); k.stat(7); K.stat(8);
  var i: I := k; i.m(9); var e: D := new D(); e.t(); e.stat(10); return 0; }
EOF
pruefe "importierte Methoden" "2.000000 3.000000 6.000000 7.000000 8.000000 9.000000 4.000000 5.000000 10.000000"

cat > "$TMP/g.lyx" <<'EOF'
type L = class { v: int64; fn Create(x: f64) { PrintLn(x); } fn st(x: f64) { PrintLn(x); } };
fn main(): int64 { var k: L := new L(2); L.st(4); return 0; }
EOF
pruefe "lokaler Konstruktor und statischer Aufruf" "2.000000 4.000000"

cat > "$TMP/g.lyx" <<'EOF'
type S = struct { v: int64; };
fn t(p: ^f64, s: ^S): (^f64, ^S) { return (p, s); }
fn main(): int64 { var x: f64 := 2.5; var s: S; s.v := 7; var a, b := t(@x, @s); var y: f64 := a^ + 1.0; PrintLn(y);
  a^ := 9.0; PrintLn(x); var n: int64 := b^.v; PrintLn(n); var z: ^S := b; n := z^.v + 1; PrintLn(n); return 0; }
EOF
pruefe "^T aus Tupelrueckgabe" "3.500000 9.000000 7 8"

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
