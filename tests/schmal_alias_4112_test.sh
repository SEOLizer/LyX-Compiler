#!/usr/bin/env bash
# tests/schmal_alias_4112_test.sh -- #4112: `type B = int8` kuerzt an jeder Speicherstelle, auch importiert.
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
printf '%s\n' 'unit u.a;' 'pub type B = int8;' 'pub type U = u16;' > "$TMP/u/a.lyx"
prog() { printf '%s\n' "$1" 'type S = struct { f: B; a: B[2]; };' 'type K = class { f: B; pub fn m(p: B): int64 { return p as int64; } };' \
  'var g: B := 200;' 'fn p(x: B): int64 { return x as int64; }' 'fn r(x: int64): B { return x; }' 'fn main(): int64 {' \
  'var v: B := 200; PrintLn(v as int64); v := 201; PrintLn(v as int64); v := 100; v += 100; PrintLn(v as int64);' \
  'var s: S; s.f := 200; PrintLn(s.f as int64); var k: K := new K(); k.f := 200; PrintLn(k.f as int64); PrintLn(k.m(200));' \
  'PrintLn(p(200)); PrintLn(r(200) as int64); PrintLn(g as int64);' \
  'var a: B[2]; a[0] := 200; PrintLn(a[0] as int64); s.a[1] := 200; PrintLn(s.a[1] as int64);' \
  'var d: array<B> := []; push(d, 200); PrintLn(d[0] as int64);' \
  'var w: int64 := 200; PrintLn((w as B) as int64); var h: f64 := 200.0; PrintLn((h as B) as int64);' 'return 0; }' > "$TMP/w.lyx"; }
prog 'type B = int8;'
gleich "lokaler Alias" "-56 -55 -56 -56 -56 -56 -56 -56 -56 -56 -56 -56 -56 127"
prog 'import u.a;'
gleich "importierter Alias" "-56 -55 -56 -56 -56 -56 -56 -56 -56 -56 -56 -56 -56 127"
# Map-Werte: kuerzen/runden in Literal und `m[k] := v`, f32 liest wieder als Gleitkomma.
printf '%s\n' 'type B = int8;' 'type S = struct { m: Map<int64, int8>; };' 'var g: Map<int64, B> := {};' 'fn main(): int64 {' \
  'var m: Map<int64, int8> := {1: 200}; PrintLn(m[1] as int64); m[2] := 201; PrintLn(m[2] as int64);' \
  'var u: Map<pchar, uint16> := {"k": 70000}; PrintLn(u["k"] as int64); g[1] := 200; PrintLn(g[1] as int64);' \
  'var s: S; s.m := {}; s.m[1] := 200; PrintLn(s.m[1] as int64); m[1] := 100; m[1] += 100; PrintLn(m[1] as int64);' \
  'var h: Map<int64, f32> := {1: 0.1}; var z: f64 := h[1]; PrintLn((z * 1000000000.0) as int64); h[2] := 3; var y: f64 := h[2]; PrintLn(y as int64); return 0; }' > "$TMP/w.lyx"
gleich "Map-Werte" "-56 -55 4464 -56 -56 -56 100000001 3"
# Map-Felder importierter Typen, auch beim Schreiben im Unit-Rumpf, und `return {..}`.
printf '%s\n' 'unit mu;' 'pub type H = class { m: Map<int64,int8>; f: Map<int64,f32>; };' \
  'pub fn set(h: H) { h.m[2] := 200; }' 'pub fn ret(): Map<int64,int8> { return {1: 200}; }' > "$TMP/mu.lyx"
printf '%s\n' 'import mu;' 'fn main(): int64 { var h: H := new H(); h.m := {}; h.f := {}; h.m[1] := 200; set(h); PrintLn(h.m[1] as int64); PrintLn(h.m[2] as int64);' \
  'h.f[1] := 0.1; var z: f64 := h.f[1]; PrintLn((z*1000000000.0) as int64); var r: Map<int64,int8> := ret(); PrintLn(r[1] as int64); return 0; }' > "$TMP/w.lyx"
gleich "importierte Map-Felder" "-56 -56 100000001 -56"
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
