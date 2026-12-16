#!/usr/bin/env bash
# tests/lyxos_arena_3248_test.sh -- #3248: Arena-Chunk auf LyxOS.
#
# PrintChar (src/std/io.lyx) faulte auf LyxOS mit CR2=0: alloc(1) kam aus der
# Arena (src/std/alloc.lyx), die EINEN Chunk von TARGET_ARENA_CHUNK Byte per
# mmap holt. Auf LyxOS war das 256 MB, und der Kernel gibt eine einzelne
# Anforderung ab 64 MB nicht her. mmap lieferte 0, die Arena gab 0 weiter, und
# die erste Schreibung auf 0 war der Fehler. Gemessen am Geraet (QEMU, 1 GB):
# 16, 32, 48 MB ok; 64, 128, 256 MB liefern 0. Summe ueber mehrere 16-MB-
# Chunks bleibt ok (4x16 + 32 + 48 MB).
#
# Fix: LyxOS nimmt 16 MB (wie die 32-Bit-Ziele). Die Auswahl steht an DREI
# Stellen (ir_lower _irEingebauteKonst, lyxc cg- und sema-Konstanten).
#
# GEPRUEFT WIRD DER WERT DER KONSTANTE je Ziel: ein @if-Zweig, der nur bei dem
# richtigen Wert uebersetzt, und die Gegenseite (Linux 256 MB) mit. Die
# Konstante der Sema-Seite reicht zum Aufloesen von @if; die beiden anderen
# Stellen (IR und cg) stehen per Quelltext-Pruefung fest und werden am
# Geraet gemessen (tools/lyxos_lyxc_version.sh; PrintChar-Sonde: Ausgabe "A").
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

# @if-Probe: uebersetzt nur, wenn TARGET_ARENA_CHUNK den Wert $2 hat.
cat > "$TMP/chunk.lyx" <<'LYX'
unit main;
@if (TARGET_ARENA_CHUNK == 16777216) {
  pub fn main(argc: int64, argv: pchar): int64 { return 0; }
} @else {
  pub fn main(argc: int64, argv: pchar): int64 { return zz_kein_name; }
}
LYX
cat > "$TMP/chunk256.lyx" <<'LYX'
unit main;
@if (TARGET_ARENA_CHUNK == 268435456) {
  pub fn main(argc: int64, argv: pchar): int64 { return 0; }
} @else {
  pub fn main(argc: int64, argv: pchar): int64 { return zz_kein_name; }
}
LYX

# LyxOS: 16 MB. Linux: 256 MB (unveraendert).
if ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/chunk.lyx" -o "$TMP/chunk.lbf" ) >"$TMP/l16.log" 2>&1; then
  ok "LyxOS: TARGET_ARENA_CHUNK == 16 MB"
else
  no "LyxOS: TARGET_ARENA_CHUNK ist nicht 16 MB" "$(grep -m1 -i 'sema error' "$TMP/l16.log" | cut -c1-120)"
fi
if ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/chunk256.lyx" -o "$TMP/chunk256.elf" ) >"$TMP/l256.log" 2>&1; then
  ok "Linux: TARGET_ARENA_CHUNK == 256 MB (Gegenseite unveraendert)"
else
  no "Linux: TARGET_ARENA_CHUNK ist nicht 256 MB" "$(grep -m1 -i 'sema error' "$TMP/l256.log" | cut -c1-120)"
fi
# Gegenprobe: die LyxOS-Fassung darf nicht 256 MB sein (der @else-Zweig muss scheitern).
if ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/chunk256.lyx" -o "$TMP/chunk256.lbf" ) >"$TMP/l256x.log" 2>&1; then
  no "LyxOS: 256 MB wuerde durchgehen (Gegenprobe)"
else
  ok "Gegenprobe: LyxOS ist nicht 256 MB"
fi

# Die drei Stellen, die die Auswahl tragen, muessen dieselbe Regel haben.
n=$(grep -c 'arch == 7 || arch == 8 || os == 5' "$ROOT/src/ir_lower.lyx" "$ROOT/src/lyxc.lyx" | awk -F: '{s+=$2} END {print s}')
if [ "$n" = "3" ]; then ok "alle drei Stellen (IR, cg, sema) waehlen LyxOS 16 MB"; else no "Auswahl-Stellen: $n statt 3"; fi

# Wirkung der Arena bei gescheitertem Chunk, am Linux-Erzeugnis: mit ulimit -v
# schlaegt der 256-MB-Chunk fehl. Richtig ist: beide alloc liefern 0 (Code 3).
# Die alte Arena blieb mit Basis 0 stehen und gab fuer den zweiten alloc 16
# zurueck (Code 1). Ohne Grenze liefern beide einen Zeiger (Code 0).
cat > "$TMP/arena.lyx" <<'LYX'
unit main;
import src.std.alloc;
fn main(): int64 {
  var a: int64 := alloc(1);
  var b: int64 := alloc(1);
  var r: int64 := 0;
  if (a == 0) { r := r + 1; }
  if (b == 0) { r := r + 2; }
  return r;
}
LYX
if ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" "$TMP/arena.lyx" -o "$TMP/arena.elf" ) >"$TMP/arena.log" 2>&1; then
  ( ulimit -v 200000; "$TMP/arena.elf" ); rc_lim=$?
  "$TMP/arena.elf"; rc_frei=$?
  if [ "$rc_lim" = 3 ]; then ok "Arena: gescheiterter Chunk gibt 0 und laesst den Zustand stehen (Code 3)"; else no "Arena: Code $rc_lim statt 3 (1 = zweiter alloc liefert Muell-Zeiger)"; fi
  if [ "$rc_frei" = 0 ]; then ok "Arena: ohne Grenze beide Zeiger ungleich 0 (Gegenprobe)"; else no "Arena ohne Grenze: Code $rc_frei statt 0"; fi
else
  no "Arena-Probe uebersetzt nicht: $(grep -m1 -i 'error' "$TMP/arena.log" | cut -c1-100)"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
