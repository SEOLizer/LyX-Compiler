#!/bin/bash
# #2881: popcount/clz/ctz/bswap64/rotl/rotr/rotl32/rotr32 waren auf riscv
# bitweise Schleifen -- das einzige Backend ohne SWAR, auf dem Ziel mit der
# staerksten Hardware der Gruppe. Mit zugesagtem Zbb (--target-cpu=+zbb,
# rva22u64, rva23u64) ist jedes davon EIN Befehl; ohne Zusage bleiben die
# gerechneten Wege.
#
# Geprueft wird der WERT und der WEG, beides (nicht nur "liegt im Bereich",
# vgl. #1829):
#   * die Werte gegen von Hand (Python) gerechnete Erwartung, Raender
#     eingeschlossen: 0, 1, -1, nur oberstes/unterstes Bit, Weite 0, 64, 65, -1;
#   * dieselben Werte auf BEIDEN Wegen -- ohne Zbb und mit;
#   * der Weg selbst: das Zbb-Erzeugnis stirbt auf einer CPU OHNE Zbb an SIGILL
#     (der Befehl steht wirklich drin), das Grundbestand-Erzeugnis laeuft dort
#     (er steht NICHT drin -- sonst waere die Zusage zu weit gedeutet).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/bits.lyx" <<'LYX'
import std.io;
fn zeile(a: int64, b: int64, c: int64, d: int64) {
  Print(a); Print(" "); Print(b); Print(" "); Print(c); Print(" "); PrintLn(d);
}
fn eins(x: int64) {
  zeile(popcount(x), clz(x), ctz(x), bswap64(x));
}
fn rot(x: int64, n: int64) {
  zeile(rotl(x, n), rotr(x, n), rotl32(x, n), rotr32(x, n));
}
fn main(): int64 {
  eins(0); eins(1); eins(0 - 1); eins(0x8000000000000000); eins(0x0123456789ABCDEF);
  eins(0x80); eins(0x100000000);
  rot(0x0123456789ABCDEF, 0); rot(0x0123456789ABCDEF, 1); rot(0x0123456789ABCDEF, 63);
  rot(0x0123456789ABCDEF, 64); rot(0x0123456789ABCDEF, 65);
  rot(0x80000001, 1); rot(0x80000001, 31); rot(0x80000001, 32); rot(0x80000001, 33);
  rot(0 - 1, 4); rot(1, 0 - 1);
  return 0;
}
LYX

cat > "$T/erwartet.txt" <<'ERW'
0 64 64 0
1 63 0 72057594037927936
64 0 0 -1
1 0 63 128
32 7 0 -1167088121787636991
1 56 7 -9223372036854775808
1 31 32 16777216
81985529216486895 81985529216486895 2309737967 2309737967
163971058432973790 -9182379272246532361 324508639 3302352631
-9182379272246532361 163971058432973790 3302352631 324508639
81985529216486895 81985529216486895 2309737967 2309737967
163971058432973790 -9182379272246532361 324508639 3302352631
4294967298 -9223372035781033984 3 3221225472
4611686020574871552 8589934593 3221225472 3
-9223372032559808512 -9223372032559808512 2147483649 2147483649
8589934593 4611686020574871552 3 3221225472
-1 -1 4294967295 4294967295
-9223372036854775808 2 2147483648 2
ERW

run() {   # Binary, qemu-CPU
  ( ulimit -v 2000000; timeout 30 "$QEMU_RISCV64" -cpu "$2" "$1" 2>/dev/null )
}

"$LYXC" --std-path="$REPO" --target=riscv64 "$T/bits.lyx" -o "$T/base" > "$T/l.log" 2>&1 || { echo "FAIL Grundbestand uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbb "$T/bits.lyx" -o "$T/zbb" > "$T/l.log" 2>&1 || { echo "FAIL +zbb uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=rva22u64 "$T/bits.lyx" -o "$T/rva" > "$T/l.log" 2>&1 || { echo "FAIL rva22u64 uebersetzt nicht"; exit 1; }

# Die Probe selbst darf keine Annahme sein: kann der Emulator Zbb ueberhaupt
# an- und abschalten?
run "$T/zbb" rv64,zbb=true > "$T/zbb.out"
run "$T/base" rv64,zbb=false > "$T/base.out"
run "$T/rva" rv64,zbb=true > "$T/rva.out"

if diff -q "$T/base.out" "$T/erwartet.txt" >/dev/null; then pr ok "Grundbestand (Schleifen) liefert die von Hand gerechneten Werte"; else pr no "Grundbestand weicht ab: $(diff "$T/base.out" "$T/erwartet.txt" | head -3)"; fi
if diff -q "$T/zbb.out" "$T/erwartet.txt" >/dev/null; then pr ok "+zbb (CPOP/CLZ/CTZ/REV8/ROL/ROR/ROLW/RORW) liefert dieselben Werte"; else pr no "+zbb weicht ab: $(diff "$T/zbb.out" "$T/erwartet.txt" | head -3)"; fi
if diff -q "$T/rva.out" "$T/erwartet.txt" >/dev/null; then pr ok "rva22u64 setzt Zbb mit und liefert dieselben Werte"; else pr no "rva22u64 weicht ab"; fi

# Der Weg: Zbb-Befehl steht NUR mit Zusage im Erzeugnis.
( ulimit -c 0; ulimit -v 2000000; timeout 30 "$QEMU_RISCV64" -cpu rv64,zbb=false "$T/zbb" >/dev/null 2>&1 ); rc=$?
if [ "$rc" -ge 128 ]; then pr ok "Zbb-Erzeugnis stirbt auf CPU ohne Zbb (rc $rc) -- der Befehl steht wirklich drin"; else pr no "Zbb-Erzeugnis lief auf CPU ohne Zbb (rc $rc): es emittiert gar kein Zbb"; fi
if [ -s "$T/base.out" ]; then pr ok "Grundbestand laeuft auf CPU ohne Zbb -- ohne Zusage steht kein Zbb-Befehl im Erzeugnis"; else pr no "Grundbestand lief auf CPU ohne Zbb nicht"; fi
# Zusage zu weit gedeutet? +zba darf Zbb NICHT mitsetzen.
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zba "$T/bits.lyx" -o "$T/zba" > "$T/l.log" 2>&1
run "$T/zba" rv64,zbb=false,zba=true > "$T/zba.out"
if diff -q "$T/zba.out" "$T/erwartet.txt" >/dev/null; then pr ok "+zba setzt Zbb nicht mit (laeuft auf CPU ohne Zbb)"; else pr no "+zba lief auf CPU ohne Zbb nicht -- zu weite Zusage"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Zbb hinter der Zusage, Werte beider Wege gegen Handrechnung (#2881)"
