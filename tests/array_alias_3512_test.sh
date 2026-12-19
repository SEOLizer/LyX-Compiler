#!/usr/bin/env bash
# tests/array_alias_3512_test.sh -- #3512: `type F = int64[3]`.
# Vorher: len() still 0, x86 brach beim Elementzugriff ab, arm64/riscv SIGSEGV.
# Gemessen wird der WERT: lokal, global, Parameter, Feld, beide Schreibweisen,
# Alias auf Alias und auf `array<int64>` mit push.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/a.lyx" <<'LYX'
type F = int64[3];
type F2 = [3]int64;
type G = F;
type D = array<int64>;
type S = struct { a: F; };
var gf: F;
var gg: G;
fn sum(p: F): int64 { return p[0] + p[2] + len(p) * 100; }
fn main(): int64 {
  var t: F; t[0] := 1; t[2] := 9;
  PrintLn(StrFromInt(t[0] + t[2])); PrintLn(StrFromInt(len(t))); PrintLn(StrFromInt(sum(t)));
  var u: F2; u[1] := 4; PrintLn(StrFromInt(u[1])); PrintLn(StrFromInt(len(u)));
  gf[0] := 1; gf[2] := 9; gg[1] := 3;
  PrintLn(StrFromInt(gf[0] + gf[2])); PrintLn(StrFromInt(len(gf))); PrintLn(StrFromInt(gg[1])); PrintLn(StrFromInt(len(gg)));
  var s: S; s.a[1] := 6; PrintLn(StrFromInt(s.a[1])); PrintLn(StrFromInt(len(s.a)));
  var v: D; push(v, 7); push(v, 8); PrintLn(StrFromInt(v[0] + v[1])); PrintLn(StrFromInt(len(v)));
  return 0;
}
LYX
ERW="10 3 310 4 3 10 3 3 3 6 3 15 2"

PASS=0; FAIL=0
for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $opt "$TMP/a.lyx" -o "$TMP/a.$z" >"$TMP/$z.log" 2>&1); then
    echo "FAIL $z: uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/$z.log")"; FAIL=$((FAIL+1)); continue
  fi
  got=$( cd "$TMP" && timeout 60 $q "$TMP/a.$z" 2>&1 | tr '\n' ' ' ); got="${got% }"
  if [ "$got" = "$ERW" ]; then echo "PASS $z: $got"; PASS=$((PASS+1)); else echo "FAIL $z: '$got' erwartet '$ERW'"; FAIL=$((FAIL+1)); fi
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
