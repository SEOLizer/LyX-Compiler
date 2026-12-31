#!/usr/bin/env bash
# #4162: (a) x86-64 wandelte das Ergebnis von fma() bei `var v: f64 := fma(..)`
# ein zweites Mal um; (b) riscv64 brach trotz FMADD.D mit rc 1 ab.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAIL=0; PASS=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$T/f.lyx" <<'LYX'
type TK = class { V: f64; };
fn gib(x: f64): f64 { return fma(x, x, 1.0); }

var gm: f64;

fn main(): int64 {
  var a: f64 := 3.0;
  var v: f64 := fma(a, a, 1.0);
  PrintLn(v);
  var w: f64 := 0.0;
  w := fma(a, a, 2.0);
  PrintLn(w);
  PrintLn(gib(4.0));
  PrintLn(fma(a, a, 3.0));
  PrintLn(fma(a, a, 4.0) + 0.5);
  var k: TK := new TK();
  k.V := fma(a, a, 5.0);
  PrintLn(k.V);
  gm := fma(a, a, 6.0);
  PrintLn(gm);
  // eine Rundung: (1+2^-52)^2 - (1+2^-51) = 2^-104, mit zwei Rundungen 0
  var e: f64 := 1.0;
  var i: int64 := 0;
  while i < 52 { e := e / 2.0; i := i + 1; }
  var b: f64 := 1.0 + e;
  var c: f64 := 0.0 - (b * b);
  var r: f64 := fma(b, b, c);
  if r > 0.0 { PrintLn("eine Rundung"c); } else { PrintLn("zwei Rundungen"c); }
  return 0;
}
LYX
SOLL=$(printf '10.000000\n11.000000\n17.000000\n12.000000\n13.500000\n14.000000\n15.000000\neine Rundung')

lauf() {   # $1 Ziel, $2 Emulator
  if ! "$LYXC" "$T/f.lyx" --std-path="$REPO" --target="$1" -o "$T/f_$1" > "$T/$1.log" 2>&1; then
    bad "$1 uebersetzt"; grep -v '^ ' "$T/$1.log" | head -5; return
  fi
  local out; out=$( ulimit -c 0; ${2:-} "$T/f_$1" 2>&1 )
  [ "$out" = "$SOLL" ] && ok "$1" || bad "$1: '$out'"
}
# x86: fma braucht die CPU-Faehigkeit.
if grep -qw fma /proc/cpuinfo 2>/dev/null; then lauf x86_64; else echo "SKIP x86_64 ohne FMA"; fi
[ -n "$QEMU_ARM64" ] && lauf arm64 "$QEMU_ARM64" || echo "SKIP arm64"
[ -n "$QEMU_RISCV64" ] && lauf riscv64 "$QEMU_RISCV64" || echo "SKIP riscv64"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
