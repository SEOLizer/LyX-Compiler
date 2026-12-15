#!/bin/bash
# #2883 (Teil Zba): Array-Indizierung base + i*8 war auf riscv SLLI + ADD. Mit
# zugesagtem Zba (--target-cpu=+zba, rva22u64, rva23u64) ist es EIN Befehl,
# SH3ADD -- in jedem Feldzugriff und jeder Schleife ueber ein Array.
#
# Nachgewiesen wird WERT und WEG, beidseitig (#1823):
#   * das Ergebnis ist mit und ohne Zba gleich und gegen Handrechnung gerechnet;
#   * der Befehl steht NUR mit Zusage im Erzeugnis (Befehlsworte gezaehlt,
#     nicht objdump -- das Erzeugnis hat keine Sektionen, und diese objdump-
#     Fassung kennt die Erweiterung nicht ohne -M);
#   * das Zba-Erzeugnis stirbt auf einer CPU ohne Zba (SIGILL), das
#     Grundbestand-Erzeugnis laeuft dort;
#   * +zbb setzt Zba NICHT mit (Unabhaengigkeit).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/idx.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var a: [8]int64;
  var i: int64 := 0;
  while (i < 8) { a[i] := i * 1000 + 7; i := i + 1; }
  var s: int64 := 0;
  i := 0;
  while (i < 8) { var e: int64 := a[i]; s := s + e * (i + 1); i := i + 1; }
  var a0: int64 := a[0];
  var a7: int64 := a[7];
  Print(s); Print(" "); Print(a0); Print(" "); Print(a7); Print("\n");
  return 0;
}
LYX
ERW="168252 7 7007"

# Befehlsworte SH3ADD zaehlen: opcode 0x33, funct3 6, funct7 0010000
zaehle() {
  local n=0 w
  while read -r w; do
    [ $(( 0x$w & 0xFE00707F )) -eq $(( 0x20006033 )) ] && n=$((n+1))
  done < <(od -An -v -tx4 -w4 "$1" | tr -d ' ')
  echo "$n"
}
run() { ( ulimit -c 0; ulimit -v 2000000; timeout 30 "$QEMU_RISCV64" -cpu "$2" "$1" 2>/dev/null ); }

"$LYXC" --std-path="$REPO" --target=riscv64 "$T/idx.lyx" -o "$T/base" > "$T/l.log" 2>&1 || { echo "FAIL Grundbestand uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zba "$T/idx.lyx" -o "$T/zba" > "$T/l.log" 2>&1 || { echo "FAIL +zba uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbb "$T/idx.lyx" -o "$T/zbb" > "$T/l.log" 2>&1
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=rva22u64 "$T/idx.lyx" -o "$T/rva" > "$T/l.log" 2>&1

[ "$(run "$T/base" rv64,zba=false)" = "$ERW" ] && pr ok "Grundbestand (SLLI+ADD): $ERW" || pr no "Grundbestand liefert '$(run "$T/base" rv64,zba=false)'"
[ "$(run "$T/zba" rv64,zba=true)" = "$ERW" ]   && pr ok "+zba (SH3ADD): dasselbe Ergebnis $ERW" || pr no "+zba liefert '$(run "$T/zba" rv64,zba=true)'"
[ "$(run "$T/rva" rv64,zba=true,zbb=true,zbs=true)" = "$ERW" ] && pr ok "rva22u64 setzt Zba mit: dasselbe Ergebnis" || pr no "rva22u64 liefert etwas anderes"

nb=$(zaehle "$T/base"); nz=$(zaehle "$T/zba"); nr=$(zaehle "$T/rva"); nbb=$(zaehle "$T/zbb")
[ "$nb" -eq 0 ] && pr ok "ohne Zusage kein SH3ADD im Erzeugnis (0)" || pr no "ohne Zusage stehen $nb SH3ADD im Erzeugnis"
[ "$nz" -ge 2 ] && pr ok "mit +zba stehen $nz SH3ADD im Erzeugnis (Laden und Speichern)" || pr no "mit +zba stehen nur $nz SH3ADD im Erzeugnis"
[ "$nr" -ge 2 ] && pr ok "rva22u64: $nr SH3ADD" || pr no "rva22u64: $nr SH3ADD"
[ "$nbb" -eq 0 ] && pr ok "+zbb setzt Zba nicht mit (0 SH3ADD)" || pr no "+zbb liess $nbb SH3ADD ins Erzeugnis -- zu weite Zusage"

run "$T/zba" rv64,zba=false >/dev/null; rc=$?
[ "$rc" -ge 128 ] && pr ok "Zba-Erzeugnis stirbt auf CPU ohne Zba (rc $rc)" || pr no "Zba-Erzeugnis lief auf CPU ohne Zba (rc $rc)"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: SH3ADD hinter der Zba-Zusage (#2883)"
