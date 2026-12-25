#!/usr/bin/env bash
# tests/signals_ziele_4044_test.sh -- std.signals: Behandler kehrt auf x86-64, arm64 und
# riscv64 zurueck (#4044). Vor dem Fix: arm64 SIGILL beim Ruecksprung (x86-Bytes im
# Restorer), riscv64 die Restorer-Adresse als Blockiermaske des Behandlers. Gemessen: die
# Maske IM Behandler (nur SIGUSR1 = 512), Zustellungen, unveraenderte Lokale danach.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
cat > "$TMP/s.lyx" <<'LYX'
unit main;
import std.io;
import std.signals;
var maske: int64 := 0;
var zahl: int64 := 0;
fn h(s: int64) {
  var m: int64 := alloc(8);
  SignalMaskGet(m);
  maske := peek64(m);
  zahl := zahl + 1;
}
fn main(): int64 {
  var a: int64 := 1234;
  SignalSet(SIGUSR1, h as int64);
  SignalSendSelf(SIGUSR1);
  SignalSendSelf(SIGUSR1);
  PrintLn(maske); PrintLn(zahl); PrintLn(a);
  return 0;
}
LYX
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}" "linux-riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  [ "$2" = qemu-fehlt ] && { echo "SKIP $1"; continue; }
  if ! "$LYXC" --std-path="$ROOT" --target="$1" "$TMP/s.lyx" -o "$TMP/$1" >"$TMP/err" 2>&1; then
    echo "FAIL $1: $(grep -h error "$TMP/err" | head -1)"; FAIL=$((FAIL+1)); continue
  fi
  got="$(ulimit -c 0; "$2" "$TMP/$1" 2>/dev/null | tr '\n' ' ')"; rc=$?
  if [ "$got" = "512 2 1234 " ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: got='$got' rc=$rc"; FAIL=$((FAIL+1)); fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
