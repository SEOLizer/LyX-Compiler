#!/usr/bin/env bash
# tests/iface_new_4110_test.sh -- #4110: Interfaces werden strukturell erfuellt; fehlt die Methode, wird auch `new D()` abgewiesen (vorher x86 SIGSEGV, arm64 fremde Methode).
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
gleich() { # name, erwartet
  ziele_lauf "$TMP/w.lyx" --std-path="$ROOT"
  local z o
  for z in x86 arm64 riscv64; do eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$2" ] && pass "$z: $1" || fail "$z: $1 -- [$o] statt [$2] $(grep -m1 error $TMP/log_$z)"; done
}
abweisen() { # name, muster
  "$LYXC" "$TMP/w.lyx" --std-path="$ROOT" -o "$TMP/n" > "$TMP/l" 2>&1
  [ $? != 0 ] && grep -q "$2" "$TMP/l" && pass "weist ab: $1" || fail "$1: nicht abgewiesen"
}
mkdir -p "$TMP/u"; cd "$TMP" || exit 1
H='type I = interface { fn v(): int64; };
type C = class { pub fn v(): int64 { return 2; } };
type D = class { pub fn w(): int64 { return 5; } };
fn g(x: I): int64 { return x.v(); }'
w() { printf '%s\n%s\n' "$H" "$1" > "$TMP/w.lyx"; }
w 'fn mk(): I { return new C(); }
fn main(): int64 { var x: I := new C(); var y: I := mk(); x := new C(); var r: int64 := g(new C()) + x.v() + y.v(); PrintLn(r); return 0; }'
gleich "strukturell ohne implements" "6"
for body in 'fn main(): int64 { var x: I := new D(); return 0; }' 'fn main(): int64 { return g(new D()); }' \
    'fn main(): int64 { var x: I := new C(); x := new D(); return 0; }' 'fn mk(): I { return new D(); }
fn main(): int64 { return 0; }'; do
  w "$body"; abweisen "$(echo "$body" | head -c 50)" "Methode fehlt"
done
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
