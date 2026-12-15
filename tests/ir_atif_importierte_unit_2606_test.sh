#!/usr/bin/env bash
# tests/ir_atif_importierte_unit_2606_test.sh — #2606: @if/@else im Rumpf einer
# Funktion einer IMPORTIERTEN Unit auf dem IR-Weg (arm64, riscv64).
#
# sema faltet @if in der eigenen Knotentabelle; ir_lower liest importierte Units
# aus einer frisch geparsten Tabelle, in der der NK_AT_IF-Knoten stehen blieb
# und von lowerStmt STILL uebergangen wurde. Gemessen vor dem Fix: arm64 lieferte
# 0 statt 22 (x86 22). Beide Zweige und beide Formen werden gemessen -- ein Test,
# der nur den @else-Wert pruefte, waere auch von "immer der letzte Zweig" erfuellt.
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/std"
cat > "$T/std/atifprobe.lyx" <<'LYX'
unit std.atifprobe;
pub fn Zweig(): int64 {
  @if (TARGET_WINDOWS == 1) {
    return 11;
  } @else {
    return 22;
  }
}
pub fn ZweigUmgekehrt(): int64 {
  @if (TARGET_WINDOWS == 0) {
    return 33;
  } @else {
    return 44;
  }
}
pub fn Frueh(): int64 {
  @if (TARGET_WINDOWS == 0) {
    return 55;
  }
  return 66;
}
pub fn Verknuepft(): int64 {
  var r: int64 := 1;
  @if (TARGET_WINDOWS == 0 && TARGET_LINUX == 1) {
    r := 77;
  } @else {
    r := 88;
  }
  return r;
}
LYX
for f in Zweig:22 ZweigUmgekehrt:33 Frueh:55 Verknuepft:77; do
  n=${f%%:*}; w=${f##*:}
  printf 'import std.atifprobe;\nfn main(): int64 { return %s(); }\n' "$n" > "$T/p_$n.lyx"
  for z in x86 arm64 riscv64; do
    case $z in x86) tgt=""; run="" ;; arm64) tgt="--target=arm64"; run="$QEMU_ARM64" ;; riscv64) tgt="--target=riscv64"; run="$QEMU_RISCV64" ;; esac
    if [ "$z" != x86 ] && [ -z "$run" ]; then echo "SKIP $n/$z: kein qemu"; continue; fi
    if ! "$LYXC" "$T/p_$n.lyx" --std-path="$T" $tgt -o "$T/p_$n.$z" >"$T/b.log" 2>&1; then nok "$n/$z: Bau" "$(head -c 200 "$T/b.log")"; continue; fi
    if [ -z "$run" ]; then "$T/p_$n.$z" >/dev/null 2>&1; rc=$?; else $run "$T/p_$n.$z" >/dev/null 2>&1; rc=$?; fi
    if [ "$rc" = "$w" ]; then ok "$n/$z = $w"; else nok "$n/$z" "rc=$rc erwartet $w"; fi
  done
done
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
