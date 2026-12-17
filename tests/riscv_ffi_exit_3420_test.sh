#!/usr/bin/env bash
# tests/riscv_ffi_exit_3420_test.sh — #3420 (6): riscv64 stuerzt beim Prozessende
# nach FFI ueber libc nicht mehr ab.
#
# ABI: beim Eintritt haelt a0 rtld_fini (vom Lader). Der _start-Rumpf ueberschrieb
# es mit argc (`LD a0, 0(sp)`), lstart reichte das als rtld_fini an
# __libc_start_main weiter, und exit() rief am Prozessende den Zeiger 1: SIGSEGV
# NACH korrekter Ausgabe. Jetzt rettet der Rumpf a0 nach a5 (`MV a5, a0`).
#
# (1) Erzeugnis: zweites Wort des Rumpfs (Dateioffset 4096) ist beim libc-Weg
#     `MV a5, a0`; ohne FFI und mit --no-libc-init bleibt es `LD a0, 0(sp)`
#     (beide Seiten -- das Muster haengt am Weg, nicht an jedem riscv-Programm).
# (2) Lauf mit dem riscv-glibc-Sysroot (/usr/riscv64-linux-gnu): Ausgabe UND
#     Exitcode 0. Ohne Sysroot nur (1) -- das steht als HINWEIS, ist kein Nachweis.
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
if [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer riscv64 fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/ffi.lyx" <<'EOF'
import std.io;
@cap(system.ffi)
extern fn abs(x: int64): int64 link "libc.so.6";
fn main(): int64 {
  var r: int64 := abs(0 - 5);
  PrintLn(StrFromInt(r));
  return 0;
}
EOF
cat > "$TMP/plain.lyx" <<'EOF'
import std.io;
fn main(): int64 {
  PrintLn("x");
  return 0;
}
EOF
bau() { ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=riscv64 $3 "$1" -o "$2" ) >"$2.log" 2>&1; }
wort2() { xxd -s 4100 -l 4 -p "$1"; }   # zweites Wort des _start-Rumpfs (Dateioffset 4096 + 4)

bau "$TMP/ffi.lyx" "$TMP/ffi" "" || nok "ffi uebersetzt nicht: $(grep -m1 -i error "$TMP/ffi.log")"
bau "$TMP/ffi.lyx" "$TMP/ffi_nl" "--no-libc-init" || nok "ffi --no-libc-init uebersetzt nicht"
bau "$TMP/plain.lyx" "$TMP/plain" "" || nok "plain uebersetzt nicht"
w="$(wort2 "$TMP/ffi")"
[ "$w" = "93070500" ] && ok "(1) libc-Weg: _start rettet a0 (MV a5, a0)" || nok "(1) libc-Weg: zweites Wort $w statt 93070500 (MV a5, a0)"
w="$(wort2 "$TMP/ffi_nl")"
[ "$w" = "03350100" ] && ok "(1) --no-libc-init: unveraendert LD a0, 0(sp)" || nok "(1) --no-libc-init: zweites Wort $w statt 03350100"
w="$(wort2 "$TMP/plain")"
[ "$w" = "03350100" ] && ok "(1) ohne FFI: unveraendert LD a0, 0(sp)" || nok "(1) ohne FFI: zweites Wort $w statt 03350100"

if [ -d /usr/riscv64-linux-gnu/lib ] && [ -e /usr/riscv64-linux-gnu/lib/libc.so.6 ]; then
  aus="$(timeout 60 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu "$TMP/ffi" 2>&1)"; rc=$?
  if [ "$aus" = "5" ] && [ "$rc" = 0 ]; then ok "(2) Lauf mit riscv-glibc: Ausgabe [$aus], Exitcode 0"
  else nok "(2) Lauf: Ausgabe [$aus], Exitcode $rc statt [5] und 0"; fi
else
  echo "HINWEIS kein riscv-glibc-Sysroot unter /usr/riscv64-linux-gnu -- nur das Erzeugnis gemessen, nicht der Lauf"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
