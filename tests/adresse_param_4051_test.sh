#!/usr/bin/env bash
# tests/adresse_param_4051_test.sh — #4051: `@` in einer kleinen Funktion, die x86
# einbettet. Die Einbettung setzte das Argument fuer den Parameter ein: bei einem
# Literal brach der Bau ab ("Knotenart 40/41 (#2116)"), bei einem Namen lieferte
# `@x` die Adresse der Variablen des RUFERS. Gemessen: Wert und Adresse, auf
# x86_64, arm64 und riscv64.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

cat > "$TMP/a.lyx" <<'LYX'
fn ueberLocal(x: f64): int64 { var y: f64 := x; return peek64(@y); }
fn ueberParam(x: f64): int64 { return peek64(@x); }
fn ganz(x: int64): int64 { return peek64(@x); }
fn platz(x: int64): int64 { return @x; }
fn main(): int64 {
  var v: int64 := 7;
  var f: f64 := 1.5;
  PrintInt(ueberLocal(1.5)); PrintStr(" "c); PrintInt(ueberParam(f)); PrintStr(" "c);
  PrintInt(ganz(7)); PrintStr(" "c);
  var av: int64 := @v;
  if (platz(v) == av) { PrintInt(1); } else { PrintInt(0); }
  return 0;
}
LYX
SOLL="4609434218613702656 4609434218613702656 7 0"
for ziel in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || { echo "SKIP $ziel: qemu fehlt"; continue; }
  (cd "$TMP" && "$LYXC" a.lyx --std-path="$ROOT" $z -o a_$ziel > a_$ziel.log 2>&1) \
    || { fail "$ziel uebersetzt nicht: $(grep -m2 -i error "$TMP/a_$ziel.log")"; continue; }
  ist="$(cd "$TMP" && timeout 60 $q ./a_$ziel 2>&1)"; rc=$?
  [ $rc = 0 ] && [ "$ist" = "$SOLL" ] || fail "$ziel rc=$rc '$ist'"
done

[ $FAIL = 0 ] && echo "PASS: @ in eingebetteten Funktionen (#4051)"
exit $FAIL
