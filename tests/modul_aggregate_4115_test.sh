#!/usr/bin/env bash
# tests/modul_aggregate_4115_test.sh -- #4115: Modul-Arrays und -Structs ohne Region auf arm-cm
# und xtensa (kein alloc: fester Block in den Modulvariablen) und `[N]S` mit Literal auf den
# IR-Zielen (arm64/riscv64: SIGSEGV, weil das Literal inline ablegte, gelesen wurden Zeiger).
# Gemessen: Werte, Nullbelegung, schmale Elemente, [N][M], Kopien, Import; qemu.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cat > "$TMP/u.lyx" <<'LYX'
unit u;
pub var ua: [3]int64 := [7, 8, 9];
pub var uz: [4]int32;
LYX
cat > "$TMP/body.lyx" <<'LYX'
import u;
type P = struct { x: int64; y: int64; };
var z: [5]int64;
var lit: [3]int64 := [1, 2, 3];
var k: [6]int8;
var h: [3]int16;
var w: [2][3]int32;
var s: P;
var q: [2]P;
var si: P := P{ x: 4, y: 5 };
var g2: P := s;
var zz: [2]int64 := [eins(), 2];
var lp: [2]P := [P{ x: 1, y: 2 }, P{ x: 3, y: 4 }];
fn eins(): int64 { return 41; }
fn pruefe(): int64 {
  var i: int64 := 0;
  while (i < 5) { if (z[i] != 0) { return 1; } z[i] := i + 1; i := i + 1; }
  if (z[0] + z[4] != 6) { return 2; }
  if (lit[0] + lit[1] + lit[2] != 6) { return 3; }
  k[0] := 0 - 2; k[5] := 100; if (k[0] != 0 - 2 || k[5] != 100 || k[4] != 0) { return 4; }
  h[2] := 3000; if (h[2] != 3000 || h[1] != 0) { return 5; }
  w[1][2] := 70000; if (w[1][2] != 70000 || w[0][0] != 0) { return 6; }
  s.x := 11; s.y := 12; if (s.x + s.y != 23) { return 7; }
  q[0].x := 21; q[1].y := 22; if (q[0].x + q[1].y != 43 || q[1].x != 0) { return 8; }
  if (si.x + si.y != 9) { return 9; }
  if (g2.x != 0 || g2.y != 0) { return 10; }
  if (zz[0] + zz[1] != 43) { return 11; }
  if (lp[1].y + lp[0].x != 5) { return 12; }
  if (ua[0] + ua[2] != 16) { return 13; }
  uz[3] := 5; if (uz[3] != 5 || uz[0] != 0) { return 14; }
  lit[1] := 40; z[2] := 9; if (lit[1] != 40 || lit[0] != 1 || z[1] != 2 || z[3] != 4) { return 15; }
  return 42;
}
LYX
{ cat "$TMP/body.lyx"; echo 'fn main(): int64 { PrintInt(pruefe()); PrintLn(""); return 0; }'; } > "$TMP/cm.lyx"
{ cat "$TMP/body.lyx"; echo 'fn main(): int64 { return pruefe(); }'; } > "$TMP/rc.lyx"

bau() { "$LYXC" --std-path="$ROOT" -I "$TMP" --target="$1" "$TMP/$2" -o "$TMP/$3" >"$TMP/cc" 2>&1; }
# pruefe() liefert 42, sonst die Nummer der ersten falschen Pruefung.
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-}" "linux-riscv64 ${QEMU_RISCV64:-}"; do
  set -- $z
  [ -z "${2:-}" ] && { echo "SKIP $1"; continue; }
  if bau "$1" rc.lyx r; then "$2" "$TMP/r"; rc=$?; [ $rc = 42 ] && ok "$1" || no "$1" "Pruefung $rc"
  else no "$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
done
if command -v qemu-system-arm >/dev/null 2>&1; then
  if bau arm-cm4 cm.lyx cm.elf; then
    got="$(timeout 10 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/cm.elf" 2>&1 | grep -v '^qemu' | tr -d '\r')"
    [ "$got" = 42 ] && ok arm-cm || no arm-cm "Ausgabe '$got'"
  else no arm-cm "$(grep -i error "$TMP/cc" | head -2)"; fi
else echo "HINWEIS: qemu-system-arm fehlt"; fi
if bau esp32 rc.lyx x.elf; then
  if [ -n "$QEMU_XTENSA" ]; then
    python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/x.elf" "$TMP/x.user" 0x10000000 4096 >/dev/null
    timeout 10 "$QEMU_XTENSA" "$TMP/x.user"; rc=$?
    [ $rc = 42 ] && ok xtensa || no xtensa "Pruefung $rc"
  else echo "HINWEIS: qemu-xtensa fehlt"; fi
else no xtensa "$(grep -i error "$TMP/cc" | head -2)"; fi

# lokales [N]S-Literal
printf 'type P = struct { x: int64; y: int64; };\nfn main(): int64 { var lp: [2]P := [P{ x: 1, y: 2 }, P{ x: 3, y: 4 }]; return lp[0].x * 1000 + lp[0].y * 100 + lp[1].x * 10 + lp[1].y - 1192; }\n' > "$TMP/ll.lyx"
for z in "linux-arm64 ${QEMU_ARM64:-}" "linux-riscv64 ${QEMU_RISCV64:-}"; do
  set -- $z
  [ -z "${2:-}" ] && continue
  if bau "$1" ll.lyx ll; then "$2" "$TMP/ll"; rc=$?; [ $rc = 42 ] && ok "lokal.$1" || no "lokal.$1" "rc=$rc"
  else no "lokal.$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
done

weg() {   # NAME ZIEL MELDUNG QUELLE
  printf '%s\nfn main(): int64 { return 0; }\n' "$4" > "$TMP/w.lyx"
  if bau "$2" w.lyx w; then no "$1" "uebersetzt"
  elif grep -q "$3" "$TMP/cc"; then ok "$1"; else no "$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
}
weg zu-gross arm-cm4 "7168 Byte" 'var a: [2000]int64;'
weg align arm-cm4 "@align ueber 8" '@align(64) var a: [4]int64;'
weg align-xtensa esp32 "@align ueber 8" '@align(64) var a: [4]int64;'
weg align-struct arm-cm4 "@align ueber 8" $'type P = struct { x: int64; };\n@align(64) var s: P;'
weg align-literal arm-cm4 "@align ueber 8" '@align(64) var a: [2]int64 := [1, 2];'
# lokale Aggregate bleiben abgewiesen (kein Heap) -- die Modulform ist der Unterschied
printf 'fn main(): int64 { var a: [4]int64; a[1] := 2; return a[1]; }\n' > "$TMP/w.lyx"
if bau arm-cm4 w.lyx w; then no lokal "uebersetzt"; elif grep -q "alloc/new" "$TMP/cc"; then ok lokal; else no lokal "$(grep -i error "$TMP/cc" | head -2)"; fi
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
