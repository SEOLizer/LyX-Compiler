#!/usr/bin/env bash
# tests/aufruftyp_4114_test.sh -- #4114: stille Fehlwerte.
# (1) int-Methode an f64 ging als Bitmuster durch (0.0); (2) der Typ eines Methodenaufrufs kam
# auf arm64/riscv64 von der gleichnamigen freien Funktion; (3) `var m := 3; g(m)` an fn(f64)
# gab 0.5; (4) `T[2][2]` war still `T[2]`.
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
mkdir -p "$TMP/u"
printf 'unit u.k4;\npub type I = class { fn m(x: int64): int64 { return x + 1; } };\n' > "$TMP/u/k4.lyx"
lauf() { # name, quelle, erwartet
  printf '%s\n' "$2" > "$TMP/p.lyx"
  ziele_lauf "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP"
  local z o
  for z in x86 arm64 riscv64; do
    eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$3" ] && pass "$z: $1" || fail "$z: $1 [$o] $(grep -i error "$TMP/log_$z" | head -2)"
  done
}
nein() { # name, quelle, meldung
  printf '%s\n' "$2" > "$TMP/p.lyx"
  ziele_lauf "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP"
  local z b
  for z in x86 arm64 riscv64; do
    eval "b=\$BRC_$z"
    [ "$b" != 0 ] && grep -qF "$3" "$TMP/log_$z" && pass "$z weist ab: $1" || fail "$z: $1 bau=$b $(head -3 "$TMP/log_$z")"
  done
}
K='type K = class { fn f(x: int64): int64 { return x + 1; } };
fn f(x: int64): f64 { return (x as f64) + 0.5; }'
lauf "gleichnamige freie f64-Funktion" "$K
fn main(): int64 { var k: K := new K(); PrintLn(k.f(3)); PrintLn(k.f(3) + 1); var r := k.f(3); PrintLn(r); PrintLn(f(3)); return 0; }" "4 5 4 3.500000"
nein "int-Methode an f64 (Initialisierung)" "$K
fn main(): int64 { var k: K := new K(); var r: f64 := k.f(3); PrintLn(r); return 0; }" "f64 erwartet, int64"
nein "int-Methode an f64 (Zuweisung)" "$K
fn main(): int64 { var k: K := new K(); var r: f64 := 0.0; r := k.f(5); PrintLn(r); return 0; }" "f64 erwartet, int64"
nein "importierte int-Methode an f64" 'import u.k4;
fn main(): int64 { var k: I := new I(); var r: f64 := k.m(3); PrintLn(r); return 0; }' "f64 erwartet, int64"
nein "var ohne Typ an fn(f64)" 'fn d(x: f64): f64 { return x + 0.5; }
fn main(): int64 { var g: fn(f64): f64 := d; var m := 3; PrintLn(g(m)); return 0; }' "f64 erwartet, int64"
nein "var ohne Typ an fn-Wert ohne Typ" 'fn d(x: f64): f64 { return x + 0.5; }
fn main(): int64 { var h := d; var m := 3; var r: f64 := h(m); PrintLn(r); return 0; }' "f64 erwartet, int64"
nein "T[2][2] ohne Startwert" 'type T = struct { a: int64; };
fn main(): int64 { var m: T[2][2]; return 0; }' "#4114"
lauf "[2][2]T bleibt" 'type T = struct { a: int64; };
fn main(): int64 { var m: [2][2]T; m[1][1].a := 5; PrintLn(m[1][1].a + m[0][1].a); return 0; }' "5"
if [ "$FAIL" -eq 0 ]; then echo "ALL PASS"; else echo "$FAIL FAIL"; exit 1; fi
