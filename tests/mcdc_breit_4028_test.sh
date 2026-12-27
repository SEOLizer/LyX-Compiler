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

# #4125: 255 Bedingungen auf arm-cm -- die Arena zieht nach 0x20002000.
# #4117: arm-cm ab 32 Bedingungen mit Paarabdeckung (n+1 Zeilen), Bericht wie x86-64.
if command -v qemu-system-arm >/dev/null 2>&1; then
  for fall in "32 31" "33 32" "40 20" "255 200"; do
    set -- $fall; n=$1; aus=$2
    programm $n $aus
    "$LYXC" --std-path="$ROOT" --mcdc-laufzeit p.lyx -o p.bin >cc 2>&1; timeout 60 ./p.bin
    "$LYXC" --mcdc-bericht=b.x p.bin.mcdc >cc 2>&1
    sed 's/return McdcWahr(0);/PrintInt(McdcWahr(0)); PrintLn(""); return 0;/' p.lyx > q.lyx
    rm -f q.elf.mcdc b.cm
    "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit q.lyx -o q.elf >cc 2>&1
    if [ $n = 255 ]; then
      grep -q "Arena ab 0x20002000" cc && ok "arm-cm n=$n: SRAM-Bedarf genannt" || no "arm-cm n=$n Hinweis" "$(head -3 cc)"
    else ! grep -q "Arena ab 0x20002000" cc && ok "arm-cm n=$n: bleibt in 8 KiB" || no "arm-cm n=$n klein" "$(head -3 cc)"; fi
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

# #4117: volle Zeilenliste ueber __lyx_mcdc_recw (34 Bedingungen, 35 Plaetze) darf weder die
# Zaehler noch den naechsten Block treffen.
if command -v qemu-system-arm >/dev/null 2>&1; then
  python3 > u.lyx <<'PY'
c = " && ".join("(b(%d)==1 || b(%d)==1)" % (i, i + 1) for i in range(0, 34, 2))
print("var v: int64 := 0;\nfn b(i: int64): int64 { return (v >> i) & 1; }")
print("fn g(): int64 { if (%s) { return 1; } return 0; }" % c)
print("fn h(a: int64, c: int64): int64 { if (a > 0 && c > 0) { return 1; } return 0; }")
print("fn main(): int64 {\n  var i: int64 := 1;\n  var x: int64 := 88172645463325252;")
print("  while (i <= 200) { x := x ^ (x << 13); x := x ^ (x >> 7); x := x ^ (x << 17); v := x | (x >> 3); var s: int64 := g(); i := i + 1; }")
print("  var t: int64 := h(1, 1) + h(0, 1) + h(1, 0);")
print("  PrintInt(McdcAuswertungen(0)); PrintStr(\",\"c); PrintInt(McdcAuswertungen(1)); PrintStr(\",\"c); PrintInt(McdcWahr(1)); PrintLn(\"\"); return 0;\n}")
PY
  "$LYXC" --std-path="$ROOT" --mcdc-laufzeit u.lyx -o u.bin >cc 2>&1; timeout 60 ./u.bin >xa 2>&1
  "$LYXC" --mcdc-bericht=u.x u.bin.mcdc >cc 2>&1
  rm -f u.elf.mcdc u.cm
  "$LYXC" --std-path="$ROOT" --target=arm-cm4 --mcdc-laufzeit u.lyx -o u.elf >cc 2>&1
  timeout 30 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel u.elf >aus 2>&1
  "$LYXC" --mcdc-bericht=u.cm u.elf.mcdc >r 2>&1
  if grep -q "35 verschiedene Zeilen" u.cm && grep -q "Zeilenliste voll" u.cm; then ok "arm-cm n=34: Zeilenliste voll bei 35"
  else no "arm-cm n=34 voll" "$(grep -m3 -i zeile u.cm) $(head -1 cc)"; fi
  if grep -q "^200,3,1$" aus && grep -q "^200,3,1$" xa; then ok "arm-cm n=34: Zaehler dahinter unversehrt"
  else no "arm-cm Zaehler" "$(head -2 aus) x86 $(head -2 xa)"; fi
  # zweite Entscheidung: alles ab ihrer Kopfzeile
  zwei() { awk '/^Entscheidung #1 /{p=1} p' "$1"; }
  if [ -n "$(zwei u.x)" ] && [ "$(zwei u.x)" = "$(zwei u.cm)" ]; then ok "arm-cm n=34: zweite Entscheidung wie x86-64"
  else no "arm-cm zweite Entscheidung" "$(diff <(zwei u.x) <(zwei u.cm) | head -3)"; fi
fi

# Ueber der Grenze (255): kein Block, der Uebersetzer sagt es.
programm 256 0
for z in $ZIELE; do
  "$LYXC" --std-path="$ROOT" --target=$z --mcdc-laufzeit p.lyx -o p.bin >cc 2>&1
  if grep -q 'mehr als 255' cc; then ok "$z n=256: Warnung"; else no "$z n=256" "$(head -3 cc)"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
