#!/usr/bin/env bash
# tests/futex_flags_3530_test.sh — #3530: die futex2-Flags kommen auf
# arm64/riscv64 am Kernelrand an (vorher: privates futex als prozess-
# uebergreifendes). Gemessen mit qemu -strace, beide Seiten: mit und ohne
# FUTEX2_PRIVATE.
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
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/f.lyx" <<'LYX'
import std.thread;
fn main(): int64 {
  var f: int64 := mmap(0, 4096, 3, 34, -1, 0);
  var p: int64 := FUTEX2_SIZE_U32 | FUTEX2_PRIVATE;
  var s: int64 := FUTEX2_SIZE_U32;
  poke32(f, 7);
  // Vergleichswert falsch: WAIT kehrt sofort zurueck.
  Futex2Wait(f, 8, p);
  Futex2Wake(f, 1, p);
  Futex2Requeue(f, f + 64, p, 7, 1, 1);
  Futex2Wait(f, 8, s);
  Futex2Wake(f, 1, s);
  Futex2Requeue(f, f + 64, s, 7, 1, 1);
  return 0;
}
LYX
soll="FUTEX_PRIVATE_FLAG|FUTEX_WAIT_BITSET FUTEX_PRIVATE_FLAG|FUTEX_WAKE FUTEX_PRIVATE_FLAG|FUTEX_CMP_REQUEUE FUTEX_WAIT_BITSET FUTEX_WAKE FUTEX_CMP_REQUEUE "
for t in arm64 riscv64; do
  [ $t = arm64 ] && q="$QEMU_ARM64" || q="$QEMU_RISCV64"
  if ! "$LYXC" --std-path="$ROOT" --target=$t "$TMP/f.lyx" -o "$TMP/f_$t" >"$TMP/log" 2>&1; then nok "$t uebersetzt nicht: $(tail -3 "$TMP/log")"; continue; fi
  ist="$( (ulimit -v 4000000; timeout 30 "$q" -strace "$TMP/f_$t") 2>&1 | grep -oE '(FUTEX_PRIVATE_FLAG\|)?FUTEX_(WAIT_BITSET|WAKE|CMP_REQUEUE)' | tr '\n' ' ')"
  if [ "$ist" = "$soll" ]; then ok "$t: PRIVATE genau dort, wo verlangt"; else nok "$t: '$ist'"; fi
done
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
