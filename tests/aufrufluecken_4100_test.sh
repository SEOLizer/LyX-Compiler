#!/usr/bin/env bash
# tests/aufrufluecken_4100_test.sh -- #4100: Lambda-PrintLn, gib()(2), d[int64](5), Methode neben
# gleichnamiger freier Funktion. Vor dem Fix: PrintLn auf arm64/riscv64 abgewiesen, pchar-Ergebnis
# eines Funktionswerts auf x86-64 als Adresse ausgegeben, `gib()(2)` Parse-Fehler.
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
lauf() { # name, quelle, erwartet
  printf '%s\n' "$2" > "$TMP/p.lyx"
  ziele_lauf "$TMP/p.lyx" --std-path="$ROOT"
  local z o
  for z in x86 arm64 riscv64; do
    eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$3" ] && pass "$z: $1" || fail "$z: $1 [$o] $(grep -i error "$TMP/log_$z" | head -2)"
  done
}
nein() { # name, quelle, meldung
  printf '%s\n' "$2" > "$TMP/p.lyx"
  ziele_lauf "$TMP/p.lyx" --std-path="$ROOT"
  local z b
  for z in x86 arm64 riscv64; do
    eval "b=\$BRC_$z"
    [ "$b" != 0 ] && grep -qF "$3" "$TMP/log_$z" && pass "$z weist ab: $1" || fail "$z: $1 bau=$b $(head -3 "$TMP/log_$z")"
  done
}
lauf "Lambda ohne Typangabe" 'fn main(): int64 { var l := fn(x: int64): int64 { return x + 1; }; PrintLn(l(2)); PrintLn(l(2) + 1); var f := fn(x: int64): f64 { return 1.5; }; PrintLn(f(2)); var s := fn(x: int64): pchar { return "ab"; }; PrintLn(s(1)); var t := s; PrintLn(t(1)); PrintLn(s(1) + "z"); return 0; }' \
  "3 4 1.500000 ab ab abz"
lauf "pchar/bool ueber Funktionswerte" 'fn d(x: int64): pchar { return "ab"; }
fn e(x: int64): bool { return true; }
type F = fn(int64): pchar;
type K = class { g: fn(int64): pchar; };
fn app(g: fn(int64): pchar) { PrintLn(g(1)); }
fn main(): int64 { var g: fn(int64): pchar := d; PrintLn(g(1)); var h: F := d; PrintLn(h(1)); var k := d; PrintLn(k(1)); app(d);
  var a: [1]fn(int64): pchar; a[0] := d; PrintLn(a[0](1)); var b: [1]fn(int64): bool; b[0] := e; PrintLn(b[0](1));
  var o: K := new K(); o.g := d; PrintLn(o.g(1)); return 0; }' "ab ab ab ab ab true ab"
lauf "gib()(x): Aufgerufener vor den Argumenten" 'fn d(x: int64): int64 { return x + 1; }
fn h(x: f64): f64 { return x + 0.5; }
fn s(x: int64): pchar { return "ab"; }
fn gib(): fn(int64): int64 { PrintLn("gib"); return d; }
fn gf(): fn(f64): f64 { return h; }
fn gs(): fn(int64): pchar { return s; }
fn arg(): int64 { PrintLn("arg"); return 2; }
type K = class { fn m(): fn(int64): int64 { return d; } };
fn main(): int64 { PrintLn(gib()(arg())); var f: f64 := gf()(2.0); PrintLn(f); PrintLn(gf()(1.0)); PrintLn(gs()(1)); var k: K := new K(); PrintLn(k.m()(6)); return 0; }' \
  "gib arg 3 2.500000 1.500000 ab 7"
nein "d[int64](5)" 'fn d<T>(x: T): T { return x; }
fn main(): int64 { PrintLn(d[int64](5)); return 0; }' "f<T>(a, b)"
nein "Funktionswert aus berechnetem Aufruf" 'fn d(x: int64): int64 { return x + 1; }
fn gib(): fn(int64): int64 { return d; }
fn main(): int64 { var a: [1]fn(): fn(int64): int64; a[0] := gib; var h := a[0](); return 0; }' "#4100"
if [ "$FAIL" -eq 0 ]; then echo "ALL PASS"; else echo "$FAIL FAIL"; exit 1; fi
