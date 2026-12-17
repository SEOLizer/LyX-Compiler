#!/usr/bin/env bash
# tests/futex2_wake_3385_test.sh — #3385 (Punkt 3): die Weckzahl von
# sys_futex_wake kommt auf Nicht-LyxOS-IR-Zielen an.
#
# Messung am Kernelrand: qemu-user -strace zeigt die Argumente, die der
# Systemaufruf tatsaechlich erreichen. Vor dem Fix sendete Futex2Wake(a, 1, f)
# auf arm64/riscv64 `FUTEX_WAKE,-1` -- die Maske (0xFFFFFFFF) stand als Weckzahl,
# die echte Zahl 1 in uaddr2, das WAKE ignoriert. Nach dem Fix `FUTEX_WAKE,1`.
#
# Dazu: die LyxOS-Bruecke mit zwei Argumenten bleibt unveraendert (FUTEX_WAKE,7),
# und eine Maske, die FUTEX_WAKE nicht abbilden kann, wird laut abgewiesen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/wake.lyx" <<'LYX'
import std.thread;

fn main(): int64 {
  var a: int64 := mmap(0, 4096, 3, 34, -1, 0);
  poke32(a, 0);
  var w: int64 := Futex2Wake(a, 1, FUTEX2_SIZE_U32 | FUTEX2_PRIVATE);
  PrintLn(w);
  return 0;
}
LYX
cat > "$TMP/zwei.lyx" <<'LYX'
fn main(): int64 {
  var a: int64 := mmap(0, 4096, 3, 34, -1, 0);
  poke32(a, 0);
  var w: int64 := sys_futex_wake(a, 7);
  PrintLn(w);
  return 0;
}
LYX
cat > "$TMP/maske.lyx" <<'LYX'
fn main(): int64 {
  var a: int64 := mmap(0, 4096, 3, 34, -1, 0);
  var w: int64 := sys_futex_wake(a, 3, 1, 0);
  PrintLn(w);
  return 0;
}
LYX

cd "$TMP" || exit 1
for t in arm64 riscv64; do
  if ! "$LYXC" --std-path="$ROOT" --target=$t wake.lyx -o wake.$t >"wake.$t.clog" 2>&1; then
    nok "wake fuer $t uebersetzt nicht"; continue
  fi
  if ! "$LYXC" --std-path="$ROOT" --target=$t zwei.lyx -o zwei.$t >/dev/null 2>&1; then
    nok "zwei fuer $t uebersetzt nicht"; continue
  fi
done
"$LYXC" --std-path="$ROOT" --target=arm64 zwei.lyx -o zwei.arm64 >/dev/null 2>&1

# Kernelrand: die Argumente des FUTEX_WAKE-Aufrufs.
wire() { (ulimit -v 2000000; "$1" -strace "$2" 2>&1 >/dev/null | grep -o 'FUTEX_WAKE,[-0-9]*' | head -1); }
for pair in "arm64:qemu:$QEMU_ARM64" "riscv64:qemu:$QEMU_RISCV64"; do
  t="${pair%%:*}"; q="${pair#*:}"; q="${q#qemu:}"
  if [ -z "$q" ]; then echo "HINWEIS: qemu fuer $t fehlt -- nicht gemessen"; continue; fi
  w="$(wire "$q" "$TMP/wake.$t")"
  if [ "$w" = "FUTEX_WAKE,1" ]; then ok "$t: Futex2Wake(a, 1) erreicht den Kernel als FUTEX_WAKE,1"
  else nok "$t: Futex2Wake(a, 1) erreicht den Kernel als '$w' (erwartet FUTEX_WAKE,1)"; fi
  z="$(wire "$q" "$TMP/zwei.$t")"
  if [ "$z" = "FUTEX_WAKE,7" ]; then ok "$t: LyxOS-Form sys_futex_wake(a, 7) unveraendert FUTEX_WAKE,7"
  else nok "$t: LyxOS-Form erreicht den Kernel als '$z' (erwartet FUTEX_WAKE,7)"; fi
done

# Maske, die FUTEX_WAKE nicht abbildet: laut abgelehnt, nicht still gesendet.
if "$LYXC" --std-path="$ROOT" --target=arm64 maske.lyx -o maske.arm64 >maske.log 2>&1; then
  nok "Maske 3 wird angenommen (sollte laut abgelehnt werden)"
elif grep -q "Maske ungleich FUTEX_BITSET_MATCH_ANY" maske.log; then
  ok "Maske 3 wird laut abgelehnt"
else
  nok "Maske 3 abgelehnt, aber ohne Meldung (siehe $TMP/maske.log)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
