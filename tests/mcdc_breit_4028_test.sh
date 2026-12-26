#!/usr/bin/env bash
# tests/mcdc_breit_4028_test.sh -- Paarabdeckung ueber 31 Bedingungen (#4028): die Zeile aus
# 2n+1 Bits liegt in mehreren Woertern. Gemessen wird der Bericht echter Laeufe: genau die eine
# ausgelassene Bedingung ist NICHT abgedeckt, und arm64/riscv64 (qemu) berichten dasselbe wie x86-64.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
ZIELE="linux"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv64"

# n Bedingungen (k != i); Laeufe: k = -1 (alle wahr) und k = i fuer jedes i ausser `aus`.
programm() {   # n aus
  { printf 'var w: int64 := 0;\nfn f(k: int64) {\n  if (k != 0'
    i=1; while [ $i -lt $1 ]; do printf ' && k != %d' $i; i=$((i+1)); done
    printf ') { w := w + 1; }\n}\nfn main(): int64 {\n  f(0-1); f(0-1);\n  var i: int64 := 0;\n'
    printf '  while (i < %d) { if (i != %d) { f(i); f(i); } i := i + 1; }\n  return McdcWahr(0);\n}\n' $1 $2
  } > p.lyx
}

for fall in "31 30" "32 31" "33 32" "64 40" "100 99" "255 200"; do
  set -- $fall; n=$1; aus=$2
  programm $n $aus
  for z in $ZIELE; do
    run=""; [ $z = arm64 ] && run="$QEMU_ARM64"; [ $z = riscv64 ] && run="$QEMU_RISCV64"
    rm -f p.bin p.bin.mcdc "b.$z"
    if ! "$LYXC" --std-path="$ROOT" --target=$z --mcdc-laufzeit p.lyx -o p.bin >cc 2>&1; then
      no "$z n=$n uebersetzt" "$(grep -i error cc | head -1)"; continue
    fi
    ( ulimit -v 2000000; timeout 60 $run ./p.bin ); rc=$?
    "$LYXC" --mcdc-bericht="b.$z" p.bin.mcdc >cc 2>&1
    da="$(grep -c 'Bedingung [0-9]*: abgedeckt' "b.$z" 2>/dev/null)"
    fehl="$(grep -o 'Bedingung [0-9]*: NICHT' "b.$z" 2>/dev/null | grep -o '[0-9]*' | paste -sd,)"
    kopf="$n Bedingungen, $n verschiedene Zeilen"   # k = -1 plus n-1 Faelle; da zaehlt die Schleifenbedingung mit
    if [ $rc = 2 ] && [ "$da" = $n ] && [ "$fehl" = "$aus" ] && grep -q "$kopf" "b.$z"; then
      ok "$z n=$n: nur Bedingung $aus offen"
    else
      no "$z n=$n" "rc=$rc abgedeckt=$da offen=$fehl $(sed -n 1p "b.$z" 2>/dev/null) $(head -1 cc)"
    fi
    if [ $z != linux ]; then
      if cmp -s b.linux "b.$z"; then ok "$z n=$n: Bericht wie x86-64"; else no "$z n=$n Bericht" "$(diff b.linux "b.$z" | head -3)"; fi
    fi
  done
done

# #4117: arm-cm ab 32 Bedingungen mit Paarabdeckung (n+1 Zeilen), Bericht wie x86-64.
if command -v qemu-system-arm >/dev/null 2>&1; then
  for fall in "32 31" "33 32" "40 20"; do
    set -- $fall; n=$1; aus=$2
    programm $n $aus
    "$LYXC" --std-path="$ROOT" --mcdc-laufzeit p.lyx -o p.bin >cc 2>&1; timeout 60 ./p.bin
    "$LYXC" --mcdc-bericht=b.x p.bin.mcdc >cc 2>&1
    sed 's/return McdcWahr(0);/PrintInt(McdcWahr(0)); PrintLn(""); return 0;/' p.lyx > q.lyx
    rm -f q.elf.mcdc b.cm
    "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit q.lyx -o q.elf >cc 2>&1
    timeout 20 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel q.elf >aus 2>&1
    "$LYXC" --mcdc-bericht=b.cm q.elf.mcdc >r 2>&1
    da="$(grep -c 'Bedingung [0-9]*: abgedeckt' b.cm 2>/dev/null)"
    fehl="$(grep -o 'Bedingung [0-9]*: NICHT' b.cm 2>/dev/null | grep -o '[0-9]*' | paste -sd,)"
    if [ "$da" = $n ] && [ "$fehl" = "$aus" ] && ! grep -q "Zeilenliste voll" b.cm; then ok "arm-cm n=$n: nur Bedingung $aus offen"
    else no "arm-cm n=$n" "abgedeckt=$da offen=$fehl $(head -1 cc) $(head -2 aus)"; fi
    if cmp -s <(sed 's/p\.lyx/X/g' b.x) <(sed 's/q\.lyx/X/g' b.cm); then ok "arm-cm n=$n: Bericht wie x86-64"
    else no "arm-cm n=$n Bericht" "$(diff b.x b.cm | head -3)"; fi
  done
fi

# Ueber der Grenze (255): kein Block, der Uebersetzer sagt es.
programm 256 0
for z in $ZIELE; do
  "$LYXC" --std-path="$ROOT" --target=$z --mcdc-laufzeit p.lyx -o p.bin >cc 2>&1
  if grep -q 'mehr als 255' cc; then ok "$z n=256: Warnung"; else no "$z n=256" "$(head -3 cc)"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
