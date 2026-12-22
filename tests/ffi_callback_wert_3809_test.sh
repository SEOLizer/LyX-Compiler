#!/usr/bin/env bash
# tests/ffi_callback_wert_3809_test.sh -- #3809: an einem fn(...)-Parameter einer extern fn
# mit Gleitkomma in der Signatur ist NUR ein Funktionsname (oder 0) zulaessig.
#   A. Funktionswert aus einem Aufruf (`r_f(holFn())`) wird laut abgewiesen (x86 UND IR-Weg).
#   B. Gleitkomma-ALIAS im fn(...)-Typ (`type fl = f64`) wird auch auf dem IR-Weg erkannt
#      (Variable an solchem Parameter: vorher auf arm64 still durchgelassen).
#   C. Gegenseite: Funktionsname und 0 gehen weiter; Ganzzahl-Signatur mit Aufruf-Argument bleibt.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
# lehnt/nimmt <name> <ziel-flag>: Quelle auf stdin
lehnt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" $2 --std-path="$ROOT" $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1: angenommen"
  elif grep -q '#3793' "$T/$1.log"; then ok "$1: laut abgewiesen"; else nok "$1: falsche Meldung: $(grep -m1 error "$T/$1.log")"; fi; }
nimmt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" $2 --std-path="$ROOT" $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then ok "$1: uebersetzt"
  else nok "$1: abgewiesen: $(grep -m1 error "$T/$1.log")"; fi; }
for z in x86 arm64 riscv64; do
  case $z in x86) fl="" ;; arm64) fl=--target=arm64 ;; riscv64) fl=--target=riscv64 ;; esac
  lehnt aufruf_$z "$fl" <<'E'
fn zwei(x: f64): f64 { return x * 2.0; }
fn holFn(): fn(f64): f64 { return zwei; }
@cap(system.ffi)
extern fn r_f(g: fn(f64): f64): int64 link "libx3809.so";
fn main(): int64 { return r_f(holFn()); }
E
  lehnt alias_var_$z "$fl" <<'E'
type fl = f64;
fn zwei(x: fl): fl { return x * 2.0; }
@cap(system.ffi)
extern fn r_f(g: fn(fl): fl): int64 link "libx3809.so";
fn main(): int64 { var f: fn(fl): fl := zwei; return r_f(f); }
E
  nimmt name_$z "$fl" <<'E'
fn zwei(x: f64): f64 { return x * 2.0; }
@cap(system.ffi)
extern fn r_f(g: fn(f64): f64): int64 link "libx3809.so";
fn main(): int64 { return r_f(zwei); }
E
  nimmt null_$z "$fl" <<'E'
@cap(system.ffi)
extern fn r_f(g: fn(f64): f64): int64 link "libx3809.so";
fn main(): int64 { return r_f(0); }
E
  nimmt ganzzahl_aufruf_$z "$fl" <<'E'
fn inc(x: int64): int64 { return x + 1; }
fn holFn(): fn(int64): int64 { return inc; }
@cap(system.ffi)
extern fn r_i(g: fn(int64): int64): int64 link "libx3809.so";
fn main(): int64 { return r_i(holFn()); }
E
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
