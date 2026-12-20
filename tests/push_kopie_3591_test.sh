#!/usr/bin/env bash
# tests/push_kopie_3591_test.sh -- #3591: eine METHODLOSE Klasse in einem dynamischen
# Array liegt inline und wird beim push KOPIERT (wie x86 es immer tat). Geprueft wird
# der WERT nach dem Aendern des Quellobjekts, nach dispose und nach Folgeallokationen
# (kein use-after-free), sowie die Ablehnung von `dispose arr[i]` (das Element hat
# keinen eigenen Block; Segfault vorher).
# Ziel: x86-64 nativ. arm64/riscv64 haben noch Referenz-Semantik fuer methodlose
# Klassen im dynamischen Array (`new K[n]` braucht dort dasselbe Layout, sonst
# bricht tests/new_klassen_3528_test.sh); die Angleichung ist offen (#3591).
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
type K = class { a: int64; b: int64; c: int64; d: int64; };

fn main(): int64 {
  var arr: array<K>;
  var i: int64 := 0;
  var bad: int64 := 0;
  while (i < 1000) {
    var k: K := new K();
    k.a := i;
    k.d := i + 5;
    push(arr, k);
    k.a := 99999;
    dispose k;
    var x: K := new K();
    var y: K := new K();
    x.a := 1000 + i;
    y.a := 2000 + i;
    if x.a != 1000 + i { bad += 1; }
    if y.a != 2000 + i { bad += 1; }
    dispose x;
    dispose y;
    var z: K := arr[i];
    if z.a != i { bad += 1; }
    z.a := 7;
    dispose z;
    i += 1;
  }
  var j: int64 := 0;
  while (j < len(arr)) {
    if arr[j].a != j { bad += 1; }
    if arr[j].d != j + 5 { bad += 1; }
    j += 1;
  }
  PrintLn(bad);
  return 0;
}
LYX

cat > "$TMP/ab.lyx" <<'LYX'
type K = class { a: int64; b: int64; c: int64; d: int64; };
fn main(): int64 {
  var arr: array<K>;
  var k: K := new K();
  k.a := 1;
  push(arr, k);
  dispose arr[0];
  return 0;
}
LYX

for ziel in x86; do
  case "$ziel" in x86) emu=""; tf="--target=x86_64";; arm64) emu="$QEMU_ARM64"; tf="--target=arm64";; riscv64) emu="$QEMU_RISCV64"; tf="--target=riscv64";; esac
  [ "$ziel" = x86 ] || [ -n "$emu" ] || { echo "HINWEIS: kein Emulator fuer $ziel, uebersprungen"; continue; }
  if "$LYXC" --std-path="$ROOT" $tf "$TMP/wert.lyx" -o "$TMP/wert.$ziel" >"$TMP/log.$ziel" 2>&1; then
    out="$(timeout 300 $emu "$TMP/wert.$ziel" 2>&1)"; rc=$?
    if [ "$rc" -eq 0 ] && [ "$out" = "0" ]; then ok "$ziel: Kopie im Array, dispose und Folgeobjekte ohne Fehl"
    else nok "$ziel: rc=$rc Ausgabe '$out' erwartet 0"; fi
  else nok "$ziel: Wert-Probe baut nicht: $(grep -m1 -i error "$TMP/log.$ziel")"; fi
done

# dispose arr[i] wird laut abgewiesen (kein Segfault zur Laufzeit)
if "$LYXC" --std-path="$ROOT" --target=x86_64 "$TMP/ab.lyx" -o "$TMP/ab.bin" >"$TMP/ab.log" 2>&1; then
  nok "dispose arr[i]: wurde uebersetzt, muss abgewiesen werden"
elif grep -q "#3591" "$TMP/ab.log"; then ok "dispose arr[i]: laut abgewiesen (#3591)"
else nok "dispose arr[i]: Abweisung ohne Verweis: $(grep -m1 -i error "$TMP/ab.log")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
