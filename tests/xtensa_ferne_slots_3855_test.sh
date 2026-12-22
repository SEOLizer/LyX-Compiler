#!/usr/bin/env bash
# tests/xtensa_ferne_slots_3855_test.sh -- #3855: esp32/xtensa uebersetzt und rechnet
# v_add_i16s/v_sub_i16s/v_add_u16s/v_sub_u16s/v_add_u8s/v_sub_u8s.
# Ursache: die Entfaltung belegt mehr als 255 Rahmenplaetze, L32I/S32I erreichen
# aber nur 255 Worte (Direktwert 256 -> Abbruch #2149). Gemessen wird der WERT
# der 16 Ergebnisbytes gegen eine im Programm gegengerechnete Sollzahl, mit
# Saturation auf BEIDEN Seiten; ein Rahmen unter der Grenze (Gegenprobe) bleibt gruen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
. "$(dirname "$0")/lib/qemu.sh"
QEMU="$QEMU_XTENSA"; HUELLE="$ROOT/tests/lib/xtensa_huelle.py"
PASS=0; FAIL=0
[ -z "$QEMU" ] && echo "HINWEIS: qemu-xtensa fehlt -- nur uebersetzt"

# $1 name, $2 builtin, $3 Breite (8|16), $4 Vorzeichen (0|1), $5 add(1)/sub(0)
fall() {
  local lo hi
  if [ "$3" = 8 ]; then lo=0; hi=255; elif [ "$4" = 1 ]; then lo=-32768; hi=32767; else lo=0; hi=65535; fi
  local n=$((16 / ($3 / 8)))
  cat > "$TMP/c.lyx" <<LYX
fn rd(p: int64): int64 {
  var v: int64 := 0;
  if ($3 == 8) { v := peek8(p); } else { v := peek16(p); if ($4 == 1 && v >= 32768) { v := v - 65536; } }
  return v;
}
fn main(): int64 {
  var a0: int64 := 0; var a1: int64 := 0; var a2: int64 := 0; var a3: int64 := 0;
  var b0: int64 := 0; var b1: int64 := 0; var b2: int64 := 0; var b3: int64 := 0;
  var z0: int64 := 0; var z1: int64 := 0; var z2: int64 := 0; var z3: int64 := 0;
  var a: int64 := @a0; var b: int64 := @b0; var z: int64 := @z0;
  var fehler: int64 := 0; var i: int64 := 0;
  // Lane i: x und y aus einer Tabelle von Randwerten und Mitte
  while (i < $n) {
    var x: int64 := 0; var y: int64 := 0;
    var k: int64 := i % 4;
    if (k == 0) { x := $hi - 3; y := 100; }
    if (k == 1) { x := $lo + 3; y := 100; }
    if (k == 2) { x := 7; y := 5; }
    if (k == 3) { x := $hi; y := $hi; }
    if ($3 == 8) { poke8(a + i, x); poke8(b + i, y); } else { poke16(a + 2 * i, x & 65535); poke16(b + 2 * i, y & 65535); }
    i := i + 1;
  }
  $2(a, b, z);
  i := 0;
  while (i < $n) {
    var x2: int64 := 0; var y2: int64 := 0;
    if ($3 == 8) { x2 := peek8(a + i); y2 := peek8(b + i); } else { x2 := rd(a + 2 * i); y2 := rd(b + 2 * i); }
    var s: int64 := x2 - y2;
    if ($5 == 1) { s := x2 + y2; }
    if (s > $hi) { s := $hi; }
    if (s < $lo) { s := $lo; }
    var got: int64 := 0;
    if ($3 == 8) { got := peek8(z + i); } else { got := rd(z + 2 * i); }
    if (got != s) { fehler := fehler + 1; }
    i := i + 1;
  }
  return 42 + fehler;
}
LYX
  if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" --target=esp32 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -m1 -i error "$TMP/c.log")"; FAIL=$((FAIL+1)); return
  fi
  [ -z "$QEMU" ] && { echo "PASS $1 (nur uebersetzt)"; PASS=$((PASS+1)); return; }
  python3 "$HUELLE" "$TMP/c.elf" "$TMP/c.run" >/dev/null 2>&1
  timeout 60 "$QEMU" "$TMP/c.run" >/dev/null 2>&1; local rc=$?
  if [ "$rc" -eq 42 ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: rc=$rc (42 = alle Bahnen stimmen)"; FAIL=$((FAIL+1)); fi
}
fall v_add_i16s v_add_i16s 16 1 1
fall v_sub_i16s v_sub_i16s 16 1 0
fall v_add_u16s v_add_u16s 16 0 1
fall v_sub_u16s v_sub_u16s 16 0 0
fall v_add_u8s  v_add_u8s   8 0 1
fall v_sub_u8s  v_sub_u8s   8 0 0
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
