#!/bin/bash
# tests/vektor_rechenkern_2669_test.sh -- #2669 Stufe 2 und 3
#
# Jede Operation gegen eine Referenz in Lyx, Byte fuer Byte, auch mit ziel auf
# a oder b (ganz und teilweise) und unausgerichtet. x86 nimmt den SSE-Weg,
# arm64 und riscv die skalare Entfaltung (ir_lower._vqScalar); beide muessen
# dieselbe Referenz treffen. lyxos laeuft hier nicht: Nachweis am Erzeugnis.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/v.lyx" <<'EOF'
import std.io;
import std.alloc;

fn klemm(v: int64, lo: int64, hi: int64): int64 {
  if (v < lo) { return lo; }
  if (v > hi) { return hi; }
  return v;
}
fn wort(p: int64, k: int64): int64 { return peek8(p + k * 2) | (peek8(p + k * 2 + 1) << 8); }
fn swort(p: int64, k: int64): int64 {
  var w: int64 := wort(p, k);
  if (w >= 32768) { return w - 65536; }
  return w;
}
// Referenz je Ergebnisbyte, unabhaengig von der Entfaltung in ir_lower geschrieben.
fn soll(op: int64, a: int64, b: int64, i: int64): int64 {
  var k: int64 := i / 2;
  var x: int64 := peek8(a + i);
  var y: int64 := peek8(b + i);
  var r: int64 := 0;
  if (op == 0) { r := wort(a, k) + wort(b, k); }
  if (op == 1) { r := wort(a, k) - wort(b, k); }
  if (op == 2) { r := (swort(a, k) * swort(b, k)) >> 16; }
  if (op == 3) { return klemm(x, 0, y); }
  if (op == 4) { return klemm(x, y, 255); }
  if (op == 5) { if (y >= 128) { return 0; } return peek8(a + (y & 15)); }
  if (op == 6 || op == 7) {
    var j: int64 := k;
    if (op == 7) { j := k + 8; }
    if ((i & 1) == 0) { return peek8(a + j); }
    return peek8(b + j);
  }
  if (op == 8) {
    if (i < 8) { return klemm(swort(a, i), 0, 255); }
    return klemm(swort(b, i - 8), 0, 255);
  }
  if (op == 9) { return klemm(x + y, 0, 255); }
  if (op == 10) { return klemm(x - y, 0, 255); }
  if (op == 11) { r := klemm(swort(a, k) + swort(b, k), 0 - 32768, 32767); }
  if (op == 12) { r := klemm(swort(a, k) - swort(b, k), 0 - 32768, 32767); }
  if (op == 13) { r := klemm(wort(a, k) + wort(b, k), 0, 65535); }
  if (op == 14) { r := klemm(wort(a, k) - wort(b, k), 0, 65535); }
  return (r >> ((i & 1) * 8)) & 255;
}
fn ruf(op: int64, a: int64, b: int64, z: int64) {
  if (op == 0) { v_add_i16(a, b, z); }
  if (op == 1) { v_sub_i16(a, b, z); }
  if (op == 2) { v_mulhi_i16(a, b, z); }
  if (op == 3) { v_min_u8(a, b, z); }
  if (op == 4) { v_max_u8(a, b, z); }
  if (op == 5) { v_shuffle8(a, b, z); }
  if (op == 6) { v_unpack_lo8(a, b, z); }
  if (op == 7) { v_unpack_hi8(a, b, z); }
  if (op == 8) { v_pack_u8s(a, b, z); }
  if (op == 9) { v_add_u8s(a, b, z); }
  if (op == 10) { v_sub_u8s(a, b, z); }
  if (op == 11) { v_add_i16s(a, b, z); }
  if (op == 12) { v_sub_i16s(a, b, z); }
  if (op == 13) { v_add_u16s(a, b, z); }
  if (op == 14) { v_sub_u16s(a, b, z); }
}
// Randwerte in den ersten Runden, danach Muster.
fn byte(runde: int64, i: int64, seite: int64): int64 {
  if (runde == 0) { return 255; }
  if (runde == 1) { return ((i & 1) * 128); }                     // Worte 0x8000 = -32768
  if (runde == 2) { return ((i & 1) * 127) | ((1 - (i & 1)) * 255); }   // 0x7FFF
  if (runde == 3) { return seite * 255; }
  if (runde == 4) { return (1 - seite) * 255; }
  return (runde * 97 + i * (31 + seite * 14) + seite * 111 + (runde * i) / 3) & 255;
}

fn main(): int64 {
  var buf: int64 := alloc(96);
  var kopie: int64 := alloc(96);
  var erw: int64 := alloc(16);
  var fehler: int64 := 0;
  var op: int64 := 0;
  while (op < 15) {
    var lage: int64 := 0;
    // Lage: 0 getrennt, 1 ziel==a, 2 ziel==b, 3 ziel=a+3, 4 ziel=b-5, 5 unausgerichtet
    while (lage < 6) {
      var runde: int64 := 0;
      while (runde < 24) {
        var i: int64 := 0;
        while (i < 96) { poke8(buf + i, 0x5A); i := i + 1; }
        var a: int64 := buf + 16; var b: int64 := buf + 48; var z: int64 := buf + 72;
        if (lage == 1) { z := a; }
        if (lage == 2) { z := b; }
        if (lage == 3) { z := a + 3; }
        if (lage == 4) { z := b - 5; }
        if (lage == 5) { a := buf + 1 + (runde & 7); b := buf + 41; z := buf + 67; }
        i := 0;
        while (i < 16) { poke8(a + i, byte(runde, i, 0)); poke8(b + i, byte(runde, i, 1)); i := i + 1; }
        i := 0;
        while (i < 96) { poke8(kopie + i, peek8(buf + i)); i := i + 1; }
        i := 0;
        while (i < 16) { poke8(erw + i, soll(op, a, b, i)); i := i + 1; }
        ruf(op, a, b, z);
        i := 0;
        while (i < 96) {
          var w: int64 := peek8(kopie + i);
          var d: int64 := (buf + i) - z;
          if (d >= 0 && d < 16) { w := peek8(erw + d); }
          if (peek8(buf + i) != w) {
            if (fehler < 5) { PrintStr("FAIL op/lage/runde/byte "c); PrintIntLn(op); PrintIntLn(lage); PrintIntLn(runde); PrintIntLn(i); }
            fehler := fehler + 1;
          }
          i := i + 1;
        }
        runde := runde + 1;
      }
      lage := lage + 1;
    }
    op := op + 1;
  }
  // v_movemask8: Bit i = oberstes Bit von Byte i
  var r2: int64 := 0;
  while (r2 < 40) {
    var m: int64 := 0;
    var j: int64 := 0;
    while (j < 16) {
      var v: int64 := byte(r2, j, 0);
      if (r2 >= 24) { v := 0; if (j == r2 - 24) { v := 128; } }
      poke8(buf + 3 + j, v);
      m := m | ((v >> 7) << j);
      j := j + 1;
    }
    var ist: int64 := v_movemask8(buf + 3);
    if (ist != m) { PrintStr("FAIL movemask "c); PrintIntLn(r2); PrintIntLn(ist); fehler := fehler + 1; }
    r2 := r2 + 1;
  }
  if (fehler == 0) { PrintStr("ALL PASS\n"c); }
  PrintIntLn(fehler);
  return 0;
}
EOF

lauf() {   # name, emulator, lyxc-Optionen...
  local n="$1" emu="$2"; shift 2
  if ! "$LYXC" --std-path=. "$@" "$T/v.lyx" -o "$T/v_$n" > "$T/c.$n" 2>&1; then
    nok "$n: uebersetzt nicht" "$(grep -a error "$T/c.$n" | head -3)"; return
  fi
  local aus; aus="$(cd "$T" && timeout 600 $emu "./v_$n" 2>&1)"
  rm -f "$T"/qemu_*.core
  case "$aus" in
    *"ALL PASS"*) ok "$n: 15 Operationen und v_movemask8 gleich der Referenz" ;;
    *) nok "$n" "$(echo "$aus" | tr '\n' ' ' | cut -c1-200)" ;;
  esac
}
lauf x86 "" --target-cpu=sse4
for Z in arm64 riscv; do
  EMU="$QEMU_ARM64"; [ "$Z" = riscv ] && EMU="$QEMU_RISCV64"
  if [ -z "$EMU" ] || ! command -v ${EMU%% *} > /dev/null 2>&1; then echo "SKIP $Z: kein Emulator"; continue; fi
  lauf $Z "$EMU" --target=$Z
done

# x86: die Befehle stehen wirklich drin (kein stiller Rueckfall)
HEX="$(xxd -p "$T/v_x86" 2>/dev/null | tr -d '\n')"
if "$LYXC" --std-path=. --target=lyxos "$T/v.lyx" -o "$T/v_lyxos" > "$T/c.lyxos" 2>&1; then
  LHEX="$(xxd -p "$T/v_lyxos" | tr -d '\n')"
else
  nok "lyxos: uebersetzt nicht" "$(grep -a error "$T/c.lyxos" | head -3)"; LHEX=""
fi
for OP in fd f9 e5 da de 60 68 67 d7; do
  c=c1; [ $OP = d7 ] && c=c0
  echo "$HEX"  | grep -q "660f$OP$c" || nok "x86: Opcode 66 0f $OP fehlt"
  echo "$LHEX" | grep -q "660f$OP$c" || nok "lyxos: Opcode 66 0f $OP fehlt"
done
echo "$HEX" | grep -q "660f3800c1" && ok "x86: pshufb mit Zusage" || nok "x86: pshufb fehlt"

# arm-cm (32 Bit, 8 KB SRAM): je Operation ein kleines Programm, Ausgabe wie x86.
if command -v qemu-system-arm > /dev/null 2>&1; then
  schief=""
  for op in v_add_u8s v_sub_u8s v_add_i16s v_sub_i16s v_add_u16s v_sub_u16s v_add_i16 v_sub_i16 v_mulhi_i16 v_min_u8 v_max_u8 v_shuffle8 v_unpack_lo8 v_unpack_hi8 v_pack_u8s; do
    for z in x86 arm; do
      if [ $z = x86 ]; then I='import std.alloc;'; A='alloc(64)'; B='alloc(64)'; C='alloc(64)'; O='--target-cpu=sse4'
      else I=''; A=0x20000400; B=0x20000440; C=0x20000480; O='--target=arm-cm4'; fi   # unterhalb des Stapels
      printf '%s\nfn main(): int64 {\n var a: int64 := %s; var b: int64 := %s; var z: int64 := %s;\n var i: int64 := 0;\n while (i < 16) { poke8(a + i, 200 + i); poke8(b + i, 100 + i); i := i + 1; }\n %s(a, b, z);\n i := 0;\n while (i < 16) { PrintInt(peek8(z + i)); PrintStr(" "c); i := i + 1; }\n PrintLn(""c);\n return 0;\n}\n' "$I" "$A" "$B" "$C" "$op" > "$T/o.lyx"
      "$LYXC" --std-path=. $O "$T/o.lyx" -o "$T/o_$z" > "$T/c.o" 2>&1 || { schief="$schief $op(bau-$z)"; : > "$T/o_$z"; }
    done
    soll="$("$T/o_x86" | tr -d ' \n')"
    ist="$(timeout 10 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$T/o_arm" 2>&1 | grep -v terminating | tr -d ' \r\n')"
    [ -n "$soll" ] && [ "$soll" = "$ist" ] || schief="$schief $op"
  done
  if [ -z "$schief" ]; then ok "arm-cm: 15 Operationen gleich x86"; else nok "arm-cm weicht ab:$schief"; fi
else
  echo "SKIP arm-cm: kein qemu-system-arm"
fi

# v_shuffle8 ohne Zusage: Meldung mit Featuregruppe
printf 'import std.alloc;\nfn main(): int64 { var p: int64 := alloc(48); v_shuffle8(p, p + 16, p + 32); return 0; }\n' > "$T/s.lyx"
if "$LYXC" --std-path=. --target-cpu=x86-64 "$T/s.lyx" -o "$T/s" > "$T/c.s" 2>&1; then
  nok "v_shuffle8 uebersetzt ohne sse4"
elif grep -aq sse4 "$T/c.s"; then ok "v_shuffle8 ohne sse4: Meldung nennt die Gruppe"
else nok "v_shuffle8: andere Meldung" "$(head -3 "$T/c.s")"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
