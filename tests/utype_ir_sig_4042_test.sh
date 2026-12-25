#!/usr/bin/env bash
# tests/utype_ir_sig_4042_test.sh -- #4042: Einheiten an Parametern/Rueckgabe freier
# Funktionen auf arm64/riscv64 (Werte je Ziel); `var m := 3; f(m)` an f64 laut.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
ZIELE_ALLE="x86"
. "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/qemu.sh"
[ -n "$QEMU_ARM64" ] && ZIELE_ALLE="$ZIELE_ALLE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE_ALLE="$ZIELE_ALLE riscv64"
bau() { # ziel
  local a=""; [ "$1" = arm64 ] && a=--target=linux-arm64; [ "$1" = riscv64 ] && a=--target=linux-riscv64
  rm -f "$TMP/g"; "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP" $a -o "$TMP/g" > "$TMP/l" 2>&1
}
wert() { # name, ziele, quelle, erwartet
  local z q o
  printf '%s\n' "$3" > "$TMP/g.lyx"
  for z in $2; do
    case " $ZIELE_ALLE " in *" $z "*) ;; *) continue;; esac
    q=""; [ "$z" = arm64 ] && q=$QEMU_ARM64; [ "$z" = riscv64 ] && q=$QEMU_RISCV64
    bau "$z"
    if [ -x "$TMP/g" ]; then o="$(echo $( (ulimit -v 4000000; timeout 20 $q "$TMP/g") 2>&1))"; else o="$(grep -i error "$TMP/l" | head -2)"; fi
    [ "$o" = "$4" ] && pass "$z: $1" || fail "$z: $1 -- [$o] statt [$4]"
  done
}
laut() { # name, quelle, meldung
  printf '%s\n' "$2" > "$TMP/g.lyx"; bau x86; local rc=$?
  [ $rc != 0 ] && grep -qE "$3" "$TMP/l" && [ ! -e "$TMP/g" ] && pass "weist ab: $1" || fail "$1 rc $rc: $(head -3 "$TMP/l")"
}

H='dim L;
utype M: L = 1;
utype Km: L = 1000;
utype G: L = 1 range 0..9000;'
wert "Parameter, Rueckgabe, Vorgabe, benannt" "x86 arm64 riscv64" "$H"'
fn inM(a: M): M { return a; }
fn zuKm(a: M): Km { return a; }
fn lit(): Km { return 2; }
fn dflt(a: M = 5): M { return a; }
fn zwei(a: M, b: Km): M { var r: M := a + b; return r; }
fn gg(a: G): G { return a; }
fn main(): int64 {
  var k: Km := 2;
  var m: M := inM(k);
  PrintLn(m as f64);
  PrintLn(inM(3) as f64);
  var x: Km := zuKm(m);
  PrintLn(x as f64);
  PrintLn(lit() as f64);
  m := lit();
  PrintLn(m as f64);
  PrintLn(dflt() as f64);
  PrintLn(zwei(b: k, a: 1) as f64);
  PrintLn(inM(zuKm(2000)) as f64);
  m := inM(k) + lit();
  PrintLn(m as f64);
  PrintLn(gg(k) as f64);
  return 0;
}' \
"2000.000000 3.000000 2.000000 2.000000 2000.000000 5.000000 2001.000000 2000.000000 4000.000000 2000.000000"
laut "var ohne Typ an f64" 'fn h(x: f64): f64 { return x; }
fn main(): int64 { var m := 3; PrintLn(h(m)); return 0; }' "f64 erwartet"
for z in arm64 riscv64; do
  case " $ZIELE_ALLE " in *" $z "*) ;; *) continue;; esac
  printf '%s\nfn f(a: M): M { return a; }\nfn main(): int64 { var p: fn(f64): f64 := f; return 0; }\n' "$H" > "$TMP/g.lyx"
  bau $z; [ ! -e "$TMP/g" ] && pass "$z: Funktion mit Einheit als Wert bleibt laut" || fail "$z: Funktion mit Einheit als Wert uebersetzt"
done
[ $FAIL = 0 ] && echo "ALL PASS" || { echo "$FAIL FAIL"; exit 1; }
