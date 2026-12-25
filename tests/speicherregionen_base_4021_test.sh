#!/usr/bin/env bash
# tests/speicherregionen_base_4021_test.sh -- #4021: `region ... base=ADRESSE` auf arm-cm und
# xtensa. Gemessen an der Wirkung: das Programm liest die Zelle ueber die nackte Adresse.
# arm-cm laeuft auf qemu-system-arm (CCM-RAM des STM32F405), xtensa im User-Mode mit einem
# zweiten Segment an der Adresse.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
printf 'region CCM size=64 base=0x10000000\nregion S size=64\n' > "$TMP/p.txt"

# a an base+0, b an base+8 (Zellen im 8-Byte-Abstand); c ohne feste Adresse.
cat > "$TMP/q.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var a: int64 region CCM := 1200;
var b: int64 region CCM;
var z: int64 region CCM;
var c: int64 region S := 5;
var d: int64 := 6;
var s: P region CCM;
fn main(): int64 {
  if (z != 0) { return 1; }
  b := a + 34;
  if (peek32(268435456) != 1200) { return 2; }
  if (peek32(268435464) != 1234) { return 3; }
  poke32(268435456, 77);
  if (a != 77) { return 4; }
  if (c + d != 11) { return 5; }
  s.y := 9;
  var p: int64 := s as int64;
  if (p < 268435456 || p >= 268435520 || s.y != 9) { return 6; }
  return 42;
}
LYX

if command -v qemu-system-arm >/dev/null 2>&1; then
  cat > "$TMP/m.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var a: int64 region CCM := 1200;
var b: int64 region CCM;
var z: int64 region CCM;
var c: int64 region S := 5;
var d: int64 := 6;
var s: P region CCM;
fn main(): int64 {
  b := a + 34;
  PrintInt(z); PrintLn("");
  PrintInt(peek32(268435456)); PrintLn("");
  PrintInt(peek32(268435464)); PrintLn("");
  poke32(268435456, 77);
  PrintInt(a); PrintLn("");
  PrintInt(c + d); PrintLn("");
  s.y := 9;
  var p: int64 := s as int64;
  if (p >= 268435456 && p < 268435520) { PrintInt(s.y); PrintLn(""); }
  return 0;
}
LYX
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=arm-cm4 "$TMP/m.lyx" -o "$TMP/m.elf" >"$TMP/cc" 2>&1; then
    got="$(timeout 6 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/m.elf" 2>&1 | grep -v '^qemu' | tr -d '\r' | paste -sd,)"
    [ "$got" = "0,1200,1234,77,11,9" ] && ok arm-cm-feste-adresse || no arm-cm-feste-adresse "Ausgabe '$got'"
  else no arm-cm-feste-adresse "$(grep -i error "$TMP/cc" | head -2)"; fi
else
  echo "HINWEIS: qemu-system-arm fehlt"
fi

if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=esp32 "$TMP/q.lyx" -o "$TMP/x.elf" >"$TMP/cc" 2>&1; then
  if [ -n "$QEMU_XTENSA" ]; then
    python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/x.elf" "$TMP/x.user" 0x10000000 4096 >/dev/null
    timeout 10 "$QEMU_XTENSA" "$TMP/x.user"; rc=$?
    [ $rc = 42 ] && ok xtensa-feste-adresse || no xtensa-feste-adresse "rc=$rc"
  else echo "HINWEIS: qemu-xtensa fehlt"; fi
else no xtensa-feste-adresse "$(grep -i error "$TMP/cc" | head -2)"; fi

weg() {   # NAME ZIEL PROFILZEILE MELDUNG
  printf '%s\n' "$3" > "$TMP/w.txt"
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/w.txt" --target="$2" "$TMP/w.lyx" -o "$TMP/w.bin" >"$TMP/cc" 2>&1; then no "$1" "uebersetzt"
  elif grep -q "$4" "$TMP/cc"; then ok "$1"; else no "$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
}
printf 'var a: int64 region A := 1;\nfn main(): int64 { return a; }\n' > "$TMP/w.lyx"
weg x86 linux 'region A size=64 base=0x10000000' "nur auf arm-cm und xtensa"
weg arm64 arm64 'region A size=64 base=0x10000000' "nur auf arm-cm und xtensa"
weg sram arm-cm4 'region A size=64 base=0x20001000' "SRAM des Compilers"
weg schief arm-cm4 'region A size=64 base=0x10000004' "durch 8 teilbare"
weg zahl arm-cm4 'region A size=64 base=0xZZ' "durch 8 teilbare"
printf 'region A size=64 base=0x10000000\nregion B size=64 base=0x10000020\n' > "$TMP/w.txt"
weg ueberlapp arm-cm4 "$(cat "$TMP/w.txt")" "ueberlappen"

# Zwei Structs hintereinander: mit base= unversehrt, ohne base= abgewiesen (4-Byte-Zellen).
cd "$TMP" || exit 1
cat > st.lyx <<'LYX'
type P = struct { a: int64; b: int64; c: int64; e: int64; };
var s: P region CCM;
var t: P region CCM;
fn main(): int64 {
  s.a := 1; s.b := 2; s.c := 3; s.e := 4;
  t.a := 5; t.b := 6; t.c := 7; t.e := 8;
  if (s.a*1000+s.b*100+s.c*10+s.e != 1234) { return 1; }
  if (t.a*1000+t.b*100+t.c*10+t.e != 5678) { return 2; }
  return 42;
}
LYX
printf 'region CCM size=4096 base=0x10000000\n' > st.txt
printf 'region CCM size=4096\n' > so.txt
if [ -n "$QEMU_XTENSA" ]; then
  if "$LYXC" --std-path="$ROOT" --speicherprofil=st.txt --target=esp32 st.lyx -o st.elf >cc 2>&1; then
    python3 "$ROOT/tests/lib/xtensa_huelle.py" st.elf st.user 0x10000000 4096 >/dev/null
    ( timeout 10 "$QEMU_XTENSA" ./st.user ) 2>/dev/null; rc=$?
    [ $rc = 42 ] && ok "xtensa-zwei-structs" || no "xtensa-zwei-structs" "rc=$rc"
  else no "xtensa-zwei-structs" "$(grep -i error cc | head -2)"; fi
fi
for t in arm-cm4 esp32; do
  "$LYXC" --std-path="$ROOT" --speicherprofil=so.txt --target=$t st.lyx -o x >cc 2>&1 && no "struct-ohne-base-$t" "uebersetzt" || { grep -q "Region mit base=" cc && ok "struct-ohne-base-$t" || no "struct-ohne-base-$t" "$(head -c 160 cc)"; }
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
