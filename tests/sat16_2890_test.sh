#!/bin/bash
# tests/sat16_2890_test.sh -- #2890: v_add_i16s / v_sub_i16s / v_add_u16s / v_sub_u16s.
# Gemessen wird der WERT: je Bahn gegen eine im Programm gegengerechnete
# Sollzahl, die Abnahmewerte des Issues woertlich, und die Ergebnisbytes
# aller Ziele gegen x86-64 (deckt die Vorzeichenfalle der IR-Entfaltung auf).
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/s.lyx" <<'LYX'
import std.io;
import std.alloc;

var fehler: int64 := 0;
var a: int64 := 0;
var b: int64 := 0;
var z: int64 := 0;

fn lies(p: int64, vz: bool): int64 {
  var v: int64 := peek8(p) & 255;
  v := v + (peek8(p + 1) & 255) * 256;
  if (vz && v >= 32768) { v := v - 65536; }
  return v;
}
fn schreib(p: int64, v: int64): void { poke8(p, v & 255); poke8(p + 1, (v >> 8) & 255); }

fn lauf(op: int64, x: int64, y: int64, ziel: int64): void {
  if (op == 0) { v_add_i16s(x, y, ziel); }
  if (op == 1) { v_sub_i16s(x, y, ziel); }
  if (op == 2) { v_add_u16s(x, y, ziel); }
  if (op == 3) { v_sub_u16s(x, y, ziel); }
}
fn soll(op: int64, x: int64, y: int64): int64 {
  var s: int64 := x + y;
  if (op == 1 || op == 3) { s := x - y; }
  if (op < 2) {
    if (s > 32767) { return 32767; }
    if (s < 0 - 32768) { return 0 - 32768; }
    return s;
  }
  if (s > 65535) { return 65535; }
  if (s < 0) { return 0; }
  return s;
}

// Ein Paar in allen acht Bahnen; das Ergebnis jeder Bahn muss `w` sein.
fn fest(op: int64, x: int64, y: int64, w: int64): void {
  var i: int64 := 0;
  while (i < 8) { schreib(a + 2 * i, x); schreib(b + 2 * i, y); i := i + 1; }
  lauf(op, a, b, z);
  i := 0;
  while (i < 8) {
    if (lies(z + 2 * i, op < 2) != w) {
      Print("FAIL fest op="c); PrintInt(op); Print(" x="c); PrintInt(x); Print(" y="c); PrintInt(y);
      Print(" ist="c); PrintIntLn(lies(z + 2 * i, op < 2));
      fehler := fehler + 1;
      return;
    }
    i := i + 1;
  }
}

fn rand5(i: int64): int64 {
  if (i == 0) { return 32767; }
  if (i == 1) { return 32768; }
  if (i == 2) { return 32769; }
  if (i == 3) { return 65535; }
  return 0;
}

fn main(): int64 {
  a := alloc(64); b := alloc(64); z := alloc(64);
  // Abnahmewerte: innerhalb, auf der Grenze, darueber.
  fest(0, 100, 200, 300);
  fest(0, 32000, 767, 32767);
  fest(0, 32000, 1000, 32767);
  fest(0, 0 - 32000, 0 - 768, 0 - 32768);
  fest(0, 0 - 32000, 0 - 1000, 0 - 32768);
  fest(1, 300, 100, 200);
  fest(1, 0 - 32000, 768, 0 - 32768);
  fest(1, 0 - 32000, 1000, 0 - 32768);
  fest(1, 32000, 0 - 767, 32767);
  fest(1, 32000, 0 - 1000, 32767);
  fest(2, 100, 200, 300);
  fest(2, 65000, 535, 65535);
  fest(2, 65000, 1000, 65535);
  fest(3, 300, 100, 200);
  fest(3, 200, 200, 0);
  fest(3, 100, 200, 0);

  // Randwerte kreuzweise, jedes Paar in jeder Bahn, dazu Streuwerte.
  var op: int64 := 0;
  while (op < 4) {
    var runde: int64 := 0;
    while (runde < 48) {
      var i: int64 := 0;
      while (i < 8) {
        var k: int64 := (runde + i) % 25;
        var x: int64 := rand5(k / 5);
        var y: int64 := rand5(k % 5);
        if (runde >= 32) { x := (runde * 7919 + i * 40503) & 65535; y := (runde * 30011 + i * 52361) & 65535; }
        schreib(a + 2 * i, x); schreib(b + 2 * i, y);
        schreib(z + 2 * i, 43690);
        i := i + 1;
      }
      poke8(z + 16, 90);
      lauf(op, a, b, z);
      if (peek8(z + 16) != 90) { PrintLn("FAIL mehr als 16 Byte geschrieben"c); fehler := fehler + 1; }
      Print("B"c);
      i := 0;
      while (i < 8) {
        var vz: bool := op < 2;
        var ist: int64 := lies(z + 2 * i, vz);
        var w: int64 := soll(op, lies(a + 2 * i, vz), lies(b + 2 * i, vz));
        if (ist != w) { Print("FAIL op="c); PrintInt(op); Print(" runde="c); PrintInt(runde); Print(" bahn="c); PrintIntLn(i); fehler := fehler + 1; }
        Print(" "c); PrintInt(peek8(z + 2 * i) & 255); Print(" "c); PrintInt(peek8(z + 2 * i + 1) & 255);
        i := i + 1;
      }
      PrintLn(""c);
      runde := runde + 1;
    }
    op := op + 1;
  }

  // Unausgerichtete (ungerade) Basis und Ziel == Quelle.
  var j: int64 := 0;
  while (j < 8) { schreib(a + 1 + 2 * j, 30000); schreib(b + 3 + 2 * j, 5000); j := j + 1; }
  v_add_i16s(a + 1, b + 3, a + 1);
  j := 0;
  while (j < 8) {
    if (lies(a + 1 + 2 * j, true) != 32767) { PrintLn("FAIL unausgerichtet/in place"c); fehler := fehler + 1; }
    j := j + 1;
  }
  if (fehler == 0) { PrintLn("ALL PASS"c); }
  return 0;
}
LYX

if "$LYXC" --std-path=. "$T/s.lyx" -o "$T/s_x86" > "$T/c" 2>&1; then
  "$T/s_x86" > "$T/x86.txt" 2>&1
  if grep -q '^ALL PASS' "$T/x86.txt" && [ "$(grep -c '^B' "$T/x86.txt")" = 192 ]; then ok "x86: Werte"; else nok "x86: Werte" "$(grep FAIL "$T/x86.txt" | head -3 | tr '\n' ' ')"; fi
else
  nok "x86: uebersetzt nicht" "$(grep -m3 -i error "$T/c" | tr '\n' ' ')"
fi

for Z in arm64 riscv; do
  EMU="$QEMU_ARM64"; [ "$Z" = riscv ] && EMU="$QEMU_RISCV64"
  if [ -z "$EMU" ] || ! command -v ${EMU%% *} > /dev/null 2>&1; then echo "SKIP $Z: kein Emulator"; continue; fi
  if "$LYXC" --std-path=. --target=$Z "$T/s.lyx" -o "$T/s_$Z" > "$T/c.$Z" 2>&1; then
    (cd "$T" && timeout 300 $EMU "./s_$Z" > "$Z.txt" 2>&1)
    if grep -q '^ALL PASS' "$T/$Z.txt" && cmp -s "$T/x86.txt" "$T/$Z.txt"; then ok "$Z: Werte und bytegleich zu x86"; else nok "$Z: Abweichung" "$(grep FAIL "$T/$Z.txt" | head -3 | tr '\n' ' ')"; fi
  else
    nok "$Z: uebersetzt nicht" "$(grep -m3 -i error "$T/c.$Z" | tr '\n' ' ')"
  fi
done

# Weitere Ziele mit eigener Senkung: i386 (nativ), wasm32 (node), win64 (wine).
vergleiche() { # ziel aufruf...
  if "$LYXC" --std-path=. --target=$1 "$T/s.lyx" -o "$T/s_$1" > "$T/c.$1" 2>&1; then
    "${@:2}" 2>/dev/null | tr -d '\r' > "$T/$1.txt"
    if cmp -s "$T/x86.txt" "$T/$1.txt"; then ok "$1: bytegleich zu x86"; else nok "$1: Abweichung" "$(grep -m3 FAIL "$T/$1.txt" | tr '\n' ' ')"; fi
  else
    nok "$1: uebersetzt nicht" "$(grep -m3 -i error "$T/c.$1" | tr '\n' ' ')"
  fi
}
vergleiche linux-i386 "$T/s_linux-i386"
if command -v node > /dev/null 2>&1; then
  awk '/^cat > "\$TMP\/wirt.mjs"/{f=1;next} f&&/^EOF$/{exit} f' tests/wasm32_2121_test.sh > "$T/wirt.mjs"
  # node braucht mehr Adressraum als der Deckel aus lyxc_guard zulaesst.
  vergleiche wasm32 bash -c 'ulimit -v unlimited 2>/dev/null; exec node "$1" "$2" main' _ "$T/wirt.mjs" "$T/s_wasm32"
else echo "SKIP wasm32: kein node"; fi
if command -v wine > /dev/null 2>&1; then
  vergleiche win64 env WINEDEBUG=-all timeout 120 wine "$T/s_win64"
else echo "SKIP win64: kein wine"; fi

# x86 und lyxos: der Befehl steht im Erzeugnis (66 0F ED/E9/DD/D9 C1).
for Z in x86 lyxos; do
  if [ $Z = lyxos ]; then
    "$LYXC" --std-path=. --target=lyxos "$T/s.lyx" -o "$T/s_lyxos" > "$T/c.ly" 2>&1 || { nok "lyxos: uebersetzt nicht" "$(grep -m3 -i error "$T/c.ly" | tr '\n' ' ')"; continue; }
  fi
  HEX="$(xxd -p "$T/s_$Z" | tr -d '\n')"
  fehlt=""
  for op in 660fedc1 660fe9c1 660fddc1 660fd9c1; do echo "$HEX" | grep -q "$op" || fehlt="$fehlt $op"; done
  [ -z "$fehlt" ] && ok "$Z: alle vier Befehle im Abbild" || nok "$Z: Befehle fehlen" "$fehlt"
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
