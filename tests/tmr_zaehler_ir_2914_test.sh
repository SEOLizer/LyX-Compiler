#!/usr/bin/env bash
# tests/tmr_zaehler_ir_2914_test.sh -- Ereigniszaehler der 2:1-Heilungen (#2914) auf dem
# IR-Weg (arm64, riscv64) und auf x86, mit identischer Wirkung. Geprueft wird der WERT:
# Heilung einer lokalen Kopie zaehlt genau 1, die zweite Heilung 2; der gelesene Wert
# bleibt 11. Die Kopie-Offsets sind je Ziel gemessen (x86: B=@k+8, C=@k+16; IR: B=@k-16,
# C=@k-8). Vor dem Fix (alter Compiler) brechen die IR-Ziele mit der Ablehnung ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulator unter beiden Paketnamen suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME TARGET QEMU KB KC
lauf() {
  local name="$1" tgt="$2" q="$3" kb="$4" kc="$5"
  printf 'import src.std.io;\nvar tmr_korrigiert_zaehler: int64 := 0;\nfn main(): int64 {\n  @redundant var k: int64 := 11;\n  var p: int64 := @k;\n  poke64(p + %s, 5);\n  PrintLn(k);\n  PrintLn(tmr_korrigiert_zaehler);\n  poke64(p + %s, 7);\n  PrintLn(k);\n  PrintLn(tmr_korrigiert_zaehler);\n  return 0;\n}\n' "$kb" "$kc" > "$TMP/c.$name.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target="$tgt" "$TMP/c.$name.lyx" -o "$TMP/c.$name" >"$TMP/c.$name.err" 2>&1; then no "$name" "uebersetzt nicht: $(head -c 160 "$TMP/c.$name.err")"; return; fi
  if [ -n "$q" ]; then
    if ! command -v "$q" >/dev/null 2>&1; then no "$name" "$tgt: Emulator fehlt"; return; fi
    got="$("$q" "$TMP/c.$name" 2>/dev/null | tr '\n' ' ')"
  else
    got="$("$TMP/c.$name" 2>/dev/null | tr '\n' ' ')"
  fi
  if [ "$got" = "11 1 11 2 " ]; then ok "$name"; else no "$name" "got='$got' want='11 1 11 2'"; fi
}

lauf x86 linux "" 8 16
lauf arm64 arm64 "$QEMU_ARM64" -16 -8
lauf riscv64 riscv64 "$QEMU_RISCV64" -16 -8

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
