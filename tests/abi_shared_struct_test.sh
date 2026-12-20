#!/usr/bin/env bash
# tests/abi_shared_struct_test.sh — #3802 (vorher #3555: nur laute Abweisung):
# C ruft @export-Funktionen einer .so mit Struct nach Wert (Parameter und
# Rueckgabe) auf x86-64, arm64 und riscv64. Gemessen werden die Werte; C prueft
# 16 Byte, f64/int gemischt, zwei f32, 32 Byte (MEMORY) und einen importierten Typ.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

cat > "$T/u3802.lyx" <<'EOL'
unit u3802;
pub type Imp = struct { a: int64; b: int64; c: int64; };
EOL
cat > "$T/s.lyx" <<'EOL'
import u3802;
type S16 = struct { f0: int64; f1: int64; };
type DI = struct { d: f64; i: int64; };
type FF = struct { a: f32; b: f32; };
type B = struct { a: int64; b: int64; c: int64; d: int64; };
@export fn e16(a: int64, s: S16): int64 { return a + 10 * s.f0 + 100 * s.f1; }
@export fn edi(s: DI, x: int64): int64 { return ((s.d * 4.0) as int64) + 100 * s.i + 1000 * x; }
@export fn eff(s: FF): int64 { return ((s.a * 4.0) as int64) + 100 * ((s.b * 4.0) as int64); }
@export fn eb(s: B): int64 { return s.a + 10 * s.b + 100 * s.c + 1000 * s.d; }
@export fn eimp(s: Imp): int64 { return s.a + 10 * s.b + 100 * s.c; }
@export fn m16(a: int64): S16 { var r: S16; r.f0 := a; r.f1 := a + 1; return r; }
@export fn mb(a: int64): B { var r: B; r.a := a; r.b := a + 1; r.c := a + 2; r.d := a + 3; return r; }
fn main(): int64 { return 0; }
EOL
cat > "$T/h.c" <<'EOC'
#include <stdio.h>
typedef long long ll;
typedef struct { ll f0, f1; } S16; typedef struct { double d; ll i; } DI;
typedef struct { float a, b; } FF; typedef struct { ll a, b, c, d; } B;
typedef struct { ll a, b, c; } Imp;
ll e16(ll, S16); ll edi(DI, ll); ll eff(FF); ll eb(B); ll eimp(Imp); S16 m16(ll); B mb(ll);
int main(void) {
  S16 s = {2, 3}; DI d = {1.5, 4}; FF f = {1.25f, 2.5f}; B b = {1, 2, 3, 4}; Imp i = {5, 6, 7};
  S16 r = m16(8); B q = mb(20);
  printf("%lld %lld %lld %lld %lld %lld %lld\n", e16(1, s), edi(d, 7), eff(f), eb(b), eimp(i),
         r.f0 * 100 + r.f1, q.a * 1000000 + q.b * 10000 + q.c * 100 + q.d);
  return 0;
}
EOC
erwartet="321 7406 1005 4321 765 809 20212223"

for z in x86 arm64 riscv64; do
  case $z in
    x86) CC=gcc; fl=""; lauf="" ;;
    arm64) CC=aarch64-linux-gnu-gcc; fl=--target=arm64; lauf="$QEMU_ARM64 -L /usr/aarch64-linux-gnu" ;;
    riscv64) CC=riscv64-linux-gnu-gcc; fl=--target=riscv64; lauf="$QEMU_RISCV64 -L /usr/riscv64-linux-gnu" ;;
  esac
  command -v $CC >/dev/null || { nok "$z: $CC fehlt — NICHT gemessen"; continue; }
  d="$T/$z"; mkdir -p "$d"
  (cd "$T" && "$LYXC" $fl --shared s.lyx --std-path="$ROOT" -I . -o "$d/liblyx.so") >"$d/log" 2>&1 || { nok "$z: $(grep -m1 error "$d/log")"; continue; }
  $CC -O1 "$T/h.c" "$d/liblyx.so" -o "$d/h" 2>>"$d/log" || { nok "$z: Host baut nicht"; continue; }
  if [ $z = x86 ]; then aus="$(LD_LIBRARY_PATH="$d" timeout 60 "$d/h" 2>&1)"
  else aus="$(timeout 60 $lauf -E LD_LIBRARY_PATH="$d" "$d/h" 2>&1)"; fi
  if [ "$aus" = "$erwartet" ]; then ok "$z: alle Werte wie in C"; else nok "$z: $aus"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
