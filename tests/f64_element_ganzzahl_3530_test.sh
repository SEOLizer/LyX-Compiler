#!/usr/bin/env bash
# tests/f64_element_ganzzahl_3530_test.sh -- #3530: `f[1] := 2` an ein f64-/f32-Arrayelement legt den Wert 2.0 ab
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null

# pruef <name> <datei> [flags] -- auf allen verfuegbaren Zielen rc 0 erwartet
pruef() {
  local z t rc
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f "$TMP/p.bin"
    ( cd "$TMP" && "$LYXC" "$2" --std-path="$ROOT" $t $3 -o "$TMP/p.bin" ) >"$TMP/c.log" 2>&1
    if [ ! -f "$TMP/p.bin" ]; then echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i 'error\|lyxc:' "$TMP/c.log")"; FAIL=$((FAIL+1)); continue; fi
    case "$z" in
      linux) timeout 20 "$TMP/p.bin" ;;
      arm64) timeout 40 "$QEMU_ARM64" "$TMP/p.bin" ;;
      riscv64) timeout 40 "$QEMU_RISCV64" "$TMP/p.bin" ;;
    esac >/dev/null 2>&1; rc=$?
    if [ "$rc" = 0 ]; then echo "PASS $1 ($z)"; PASS=$((PASS+1)); else echo "FAIL $1 ($z): Pruefung $rc"; FAIL=$((FAIL+1)); fi
  done
}
cat > "$TMP/f.lyx" <<'E'
unit main;
type S = struct { f: [4]f64; };
var g: [4]f64;
fn p(a: f64[]) { a[1] := 3; }
fn q(a: Array<f64>) { a[0] := 4; }
var gd: f64[] := [1.0,2.0];
fn main(): int64 {
  var f: [4]f64; f[1] := 2; if (f[1] != 2.0) { return 1; }
  g[1] := 2; if (g[1] != 2.0) { return 2; }
  var d: f64[] := [1.0,2.0]; d[1] := 5; if (d[1] != 5.0) { return 3; }
  p(d); if (d[1] != 3.0) { return 4; }
  q(d); if (d[0] != 4.0) { return 8; }
  gd[1] := 9; if (gd[1] != 9.0) { return 9; }
  var w: [3]f32; w[1] := 2; if (w[1] != 2.0) { return 10; }
  var s: S; s.f[1] := 2; if (s.f[1] != 2.0) { return 5; }
  f[3] := 1.5; f[3] += 2; if (f[3] != 3.5) { return 7; }
  return 0;
}
E
pruef "Ganzzahl an Gleitkommaelement" f.lyx

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
