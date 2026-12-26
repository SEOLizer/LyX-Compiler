#!/usr/bin/env bash
# tests/feld_import_4111_test.sh -- #4111: Array-Feld eines importierten Struct-Typs als Argument -- Kopie und Rueckschreiben.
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
printf '%s\n' 'unit u.s;' 'pub type S = struct { n: int64; arr: int64[4]; ff: f64[2]; };' > "$TMP/u/s.lyx"
printf '%s\n' 'import u.s;' 'fn lies(a: int64[4]): int64 { return a[1] + a[3]; }' 'fn setz(a: int64[4]) { a[3] := 40; }' \
  'fn f(a: f64[2]): f64 { return a[1]; }' \
  'fn main(): int64 { var s: S; s.arr[1] := 7; s.arr[3] := 2; s.ff[1] := 2.5; PrintLn(lies(s.arr)); setz(s.arr); PrintLn(s.arr[3]); PrintLn(s.arr[1]); PrintLn(f(s.ff) as int64); return 0; }' > "$TMP/w.lyx"
gleich "Lesen und Rueckschreiben" "9 40 7 2"
# Gegenseite: falsche Laenge und falscher Elementtyp bleiben abgewiesen.
printf '%s\n' 'import u.s;' 'fn f(a: int64[3]): int64 { return a[1]; }' 'fn main(): int64 { var s: S; return f(s.arr); }' > "$TMP/w.lyx"
abweisen "falsche Laenge" "Laengen"
printf '%s\n' 'import u.s;' 'fn f(a: pchar[4]): int64 { return len(a); }' 'fn main(): int64 { var s: S; return f(s.arr); }' > "$TMP/w.lyx"
abweisen "falsches Element" "gleiche Elemente"
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
