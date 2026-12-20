#!/usr/bin/env bash
# tests/strnew_ir_3561_test.sh — #3561: StrNew auf dem IR-Weg (arm64, riscv64 unter
# qemu) bumpt aus der gemeinsamen Arena. WIRKUNG am Erzeugnis gemessen:
#   * jeder Block bleibt unberuehrt (kein Ueberlappen) ueber Arenagrenzen und
#     den Grossweg (>= 1 MiB) hinweg,
#   * jeder Block ist frisch genullt,
#   * 20000 StrNew(16) mit StrFree belegen nicht 1 Seite je Aufruf (Spitze unter 40 MB).
# x86-64 laeuft mit demselben Programm (Gegenmessung derselben Ausgabe).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/wert.lyx" <<'LYX'
fn main(): int64 {
  var zeiger: array<int64>;
  var k: int64 := 0;
  while (k < 20000) {
    var n: int64 := 1000;
    if k % 100 == 99 { n := 2000000; }
    var p: int64 := StrNew(n) as int64;
    if p == 0 { return 2; }
    // frisch genullt: das letzte Byte und ein Byte in der Mitte sind 0
    if peek8(p + n - 1) != 0 { return 3; }
    if peek8(p + n / 2) != 0 { return 4; }
    poke64(p, k + 1);
    push(zeiger, p);
    k += 1;
  }
  // jeder Block behaelt seinen Wert, auch nach allen Folgeanforderungen
  var i: int64 := 0;
  while (i < 20000) {
    if peek64(zeiger[i]) != i + 1 { return 5; }
    i += 1;
  }
  return 0;
}
LYX
cat > "$TMP/spitze.lyx" <<'LYX'
fn main(): int64 {
  var i: int64 := 0;
  while (i < 20000) {
    var p: pchar := StrNew(16);
    StrSetChar(p, 0, 0);
    StrFree(p);
    i += 1;
  }
  return 0;
}
LYX

probe() { # ziel name -> Ziel-Programm in $GEB
  local tf="--target=$1"; [ "$1" = x86 ] && tf="--target=x86_64"
  "$LYXC" --std-path="$ROOT" $tf "$TMP/$2.lyx" -o "$TMP/$2.$1" >"$TMP/$2.$1.log" 2>&1 ||
    { echo "  Bau $2 $1: $(grep -m1 -i error "$TMP/$2.$1.log")"; return 1; }
  GEB="$TMP/$2.$1"
}

for ziel in x86 arm64 riscv64; do
  case "$ziel" in
    x86) emu="";; arm64) emu="$QEMU_ARM64";; riscv64) emu="$QEMU_RISCV64";;
  esac
  [ "$ziel" = x86 ] || [ -n "$emu" ] || { echo "HINWEIS: kein Emulator fuer $ziel, uebersprungen"; continue; }
  if probe "$ziel" wert; then
    out="$(timeout 300 $emu "$GEB" 2>&1)"; rc=$?
    if [ "$rc" -eq 0 ]; then ok "$ziel: Bloecke unberuehrt, genullt (rc=0)"
    else nok "$ziel: rc=$rc (2 Wert NULL, 3/4 nicht genullt, 5 ueberlappt): $out"; fi
  else nok "$ziel: Wert-Probe baut nicht"; fi
  if probe "$ziel" spitze; then
    # Spitze in KB aus dem Linux-Prozessstatus (x86 nativ, Gast unter qemu: VmHWM des Gastes nicht messbar):
    # Messung ueber tests/lib/ressourcen_messen.py wie tools/ressourcen.sh
    spitze="$(cd "$ROOT" && python3 -I tests/lib/ressourcen_messen.py ${emu:-} "$GEB" 2>/dev/null | sed -n 's/.*vmhwm=\([0-9]*\).*/\1/p')"
    if [ -n "$spitze" ] && [ "$spitze" -lt 40000 ]; then ok "$ziel: 20000 StrNew/StrFree, Spitze ${spitze} KB"
    else nok "$ziel: Spitze '${spitze:-?}' KB (Schranke 40000 KB)"; fi
  else nok "$ziel: Spitze-Probe baut nicht"; fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
