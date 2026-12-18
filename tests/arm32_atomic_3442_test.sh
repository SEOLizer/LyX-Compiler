#!/usr/bin/env bash
# tests/arm32_atomic_3442_test.sh -- #3442 (MESSEN): die 32-Bit-ARM-Atomics
# (atomic_load/store/cas/fetch_add, 64-Bit-Werte) laufen als ldrexd/strexd
# unter qemu-arm. Vorher nur gelesen, nie ausgefuehrt.
# Gemessen wird die WIRKUNG: derselbe Lyx-Code gibt auf x86 und unter qemu-arm
# denselben Exitcode 42 (alle Pruefungen bestanden). Dazu am Erzeugnis: das
# Wort ldrexd r0,r1,[r2] (E1B20F9F, little-endian 9F 0F B2 E1) steht im arm32-Bild.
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
if [ -z "${QEMU_ARM32:-}" ]; then echo "FAIL qemu-arm fehlt -- NICHT gemessen"; exit 1; fi

cat > "$TMP/a.lyx" <<'EOF2'
var cell: int64 := 5;
fn main(): int64 {
  var old: int64 := atomic_fetch_add(@cell, 7);
  if (old != 5) { return 1; }
  var cas: int64 := atomic_cas(@cell, 12, 40);
  if (cas != 12) { return 2; }
  if (atomic_load(@cell) != 40) { return 3; }
  atomic_store(@cell, 9);
  if (atomic_load(@cell) != 9) { return 4; }
  var big: int64 := 4294967296 * 3 + 7;
  atomic_store(@cell, big);
  if (atomic_load(@cell) != big) { return 5; }
  var c2: int64 := atomic_cas(@cell, big, 1000000000000 + 5);
  if (c2 != big) { return 6; }
  if (atomic_load(@cell) != 1000000000005) { return 7; }
  if (atomic_fetch_add(@cell, 4294967296) != 1000000000005) { return 8; }
  if (atomic_load(@cell) != 1000000000005 + 4294967296) { return 9; }
  return 42;
}
EOF2
if ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" a.lyx -o a_x86 ) >"$TMP/x.log" 2>&1; then
  "$TMP/a_x86" >/dev/null 2>&1; rc=$?
  [ "$rc" = 42 ] && ok "[x86] Atomics: Exitcode 42" || nok "[x86] Exitcode $rc statt 42"
else nok "[x86] uebersetzt nicht"; fi
if ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" --target=arm32 a.lyx -o a_arm ) >"$TMP/a.log" 2>&1; then
  timeout 60 "$QEMU_ARM32" "$TMP/a_arm" >/dev/null 2>&1; rc=$?
  [ "$rc" = 42 ] && ok "[arm32] Atomics unter qemu-arm: Exitcode 42" || nok "[arm32] Exitcode $rc statt 42 (Pruefnummer $rc)"
  n=$(python3 -I -c 'import sys;d=open(sys.argv[1],"rb").read();print(d.count(bytes.fromhex("9f0fb2e1")))' "$TMP/a_arm")
  [ "$n" -ge 1 ] && ok "[arm32] ldrexd im Erzeugnis: $n Stelle(n)" || nok "[arm32] kein ldrexd im Erzeugnis"
else nok "[arm32] uebersetzt nicht: $(head -c 200 "$TMP/a.log")"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
