#!/usr/bin/env bash
# tests/tmr_frei32_4028_test.sh -- @redundant auf den freistehenden 32-Bit-Zielen arm-cm und
# xtensa (#4028). Gemessen an der Wirkung: eine Kopie wird ueber die feste Adresse der Region
# verfaelscht, der Voter heilt sie; drei verschiedene Werte halten an.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
# Kopie A an base+0, Kopie B 512 Zellen zu 8 Byte dahinter.
printf 'region CCM size=16384 base=0x10000000\n' > p.txt

cat > m.lyx <<'LYX'
@redundant var g: int64 region CCM := 41;
fn loc(): int64 { @redundant var x: int64 := 7; x := x + 1; return x; }
fn main(): int64 {
  g := g + 1;
  PrintInt(peek32(268439552)); PrintLn("");
  poke32(268439552, 999);
  PrintInt(g); PrintLn("");
  PrintInt(peek32(268439552)); PrintLn("");
  poke32(268435456, 998);
  PrintInt(g); PrintLn("");
  PrintInt(loc()); PrintLn("");
  poke32(268435456, 1); poke32(268439552, 2);
  PrintInt(g); PrintLn("NICHT ERREICHT");
  return 0;
}
LYX
# xtensa: ohne Ausgabe, Ergebnis ueber den Rueckgabewert; der Abbruch ist ILL (132).
cat > q.lyx <<'LYX'
@redundant var g: int64 region CCM := 41;
fn loc(): int64 { @redundant var x: int64 := 7; x := x + 1; return x; }
fn main(): int64 {
  g := g + 1;
  if (peek32(268439552) != 42) { return 1; }
  poke32(268439552, 999);
  if (g != 42 || peek32(268439552) != 42) { return 2; }
  poke32(268435456, 998);
  if (g != 42 || peek32(268435456) != 42) { return 3; }
  if (loc() != 8) { return 4; }
  if (GetArgC() < 0) { return 5; }
  return 42;
}
LYX
sed -i '/GetArgC/d' q.lyx
sed 's/  return 42;/  poke32(268435456, 1); poke32(268439552, 2);\n  return g;/' q.lyx > r.lyx

if command -v qemu-system-arm >/dev/null 2>&1; then
  for m in "" --tmr-sweep=schleife; do
    if "$LYXC" --std-path="$ROOT" --speicherprofil=p.txt --target=arm-cm4 $m m.lyx -o m.elf >cc 2>&1; then
      got="$( (timeout 6 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel m.elf 2>&1) 2>/dev/null | sed -n '1,/^qemu/p' | grep -v '^qemu' | tr -d '\r' | paste -sd,)"
      [ "$got" = "42,42,42,42,8,error: arm-cm: HardFault" ] && ok "arm-cm heilt-und-haelt $m" || no "arm-cm $m" "Ausgabe '$got'"
    else no "arm-cm $m" "$(grep -i error cc | head -2)"; fi
  done
else echo "HINWEIS: qemu-system-arm fehlt"; fi

if [ -n "$QEMU_XTENSA" ]; then
  for f in "q 42" "r 132"; do
    set -- $f
    if "$LYXC" --std-path="$ROOT" --speicherprofil=p.txt --target=esp32 $1.lyx -o $1.elf >cc 2>&1; then
      python3 "$ROOT/tests/lib/xtensa_huelle.py" $1.elf $1.user 0x10000000 16384 >/dev/null
      ( timeout 10 "$QEMU_XTENSA" ./$1.user ) 2>/dev/null; rc=$?
      [ $rc = $2 ] && ok "xtensa $1 rc=$2" || no "xtensa $1" "rc=$rc statt $2"
    else no "xtensa $1" "$(grep -i error cc | head -2)"; fi
  done
else echo "HINWEIS: qemu-xtensa fehlt"; fi

"$LYXC" --std-path="$ROOT" --speicherprofil=p.txt --target=macos-arm64 m.lyx -o x >cc 2>&1 && no macos "uebersetzt" || ok macos-abgewiesen
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
