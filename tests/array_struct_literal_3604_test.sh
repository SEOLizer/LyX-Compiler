#!/usr/bin/env bash
# tests/array_struct_literal_3604_test.sh — #3604: `array<S> := [o, o]` mit S als Struct
# auf arm64 und riscv64. Der Fehlerbericht nannte arm64; der Befund blieb aus, und der
# Test haelt das fest: o lokal, als Feld, global und als Parameter, dazu Feldzugriff
# arr[i].f und eine Kopie, die nach dem Aendern des Originals bestehen bleibt.
# Wirkung am Erzeugnis. x86-64 ist die Referenz; arm64 und riscv64 laufen unter qemu.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/p.lyx" <<'LYX'
unit main;
type S = struct { x: int64; y: int64; };
type W = struct { o: S; };
var g: S;
fn lok(o: S): int64 {
  var a: array<S> := [o, o];
  PrintInt(a[0].x); PrintStr(" "); PrintInt(a[1].y); PrintStr(" ");
  return 0;
}
fn main(): int64 {
  var o: S;
  o.x := 7; o.y := 8;
  var a: array<S> := [o, o];
  PrintInt(a[0].x); PrintStr(" "); PrintInt(a[1].y); PrintStr(" ");
  o.x := 99;
  PrintInt(a[0].x); PrintStr(" ");
  var w: W;
  w.o.x := 9; w.o.y := 10;
  var fa: array<S> := [w.o, w.o];
  PrintInt(fa[1].y); PrintStr(" ");
  g.x := 5; g.y := 6;
  var b: array<S> := [g, g];
  PrintInt(b[0].x); PrintStr(" "); PrintInt(b[1].y); PrintStr(" ");
  var p: S; p.x := 3; p.y := 4;
  lok(p);
  var c: array<S> := [p, p];
  PrintInt(c[0].y); PrintStr(" "); PrintInt(c[1].x); PrintStr("\n");
  return 0;
}
LYX
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/x86" >"$TMP/x86.log" 2>&1 || { nok "x86-64 uebersetzt nicht"; }
got=$("$TMP/x86" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$got" = "7 8 7 10 5 6 3 4 4 3" ] && ok "x86-64" || nok "x86-64: rc=$rc erhalten='$got'"
for z in arm64 riscv64; do
  flag="--target=$z"; emu="$QEMU_ARM64"; [ $z = riscv64 ] && emu="$QEMU_RISCV64"
  if ! "$LYXC" $flag "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/$z" >"$TMP/$z.log" 2>&1; then nok "$z uebersetzt nicht"; continue; fi
  got=$($emu "$TMP/$z" 2>&1); rc=$?
  [ "$rc" = 0 ] && [ "$got" = "7 8 7 10 5 6 3 4 4 3" ] && ok "$z" || nok "$z: rc=$rc erhalten='$got'"
done
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
