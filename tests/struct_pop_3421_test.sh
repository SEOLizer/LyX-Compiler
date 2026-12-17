#!/usr/bin/env bash
# tests/struct_pop_3421_test.sh — #3421: pop auf ein dynamisches Struct-Array nahm Schritt 8
# (ein Stueck des vorletzten Elements statt der Elementadresse). x86: falsche Werte/SIGSEGV,
# arm64/riscv64: SIGSEGV. Gemessen wird der WERT der zurueckgegebenen Elemente fuer Groessen 8,
# 16 und 24 Byte (je zwei Elemente, beide per pop zurueck, Reihenfolge letzter zuerst) und dass
# pop auf Ganzzahl-Arrays unveraendert bleibt. Erwartung 17 (Bitmaske der Fehler, 0 = alles ok).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cat > "$TMP/p.lyx" <<'LYX'
type S8 = struct { a: int64; };
type S16 = struct { a: int64; b: int64; };
type S24 = struct { a: int64; b: int64; c: int64; };
fn main(): int64 {
  var bad: int64 := 0;
  var a8: S8[] := [];
  var x8: S8; x8.a := 11; push(a8, x8); x8.a := 22; push(a8, x8);
  var q8: S8 := pop(a8); if q8.a != 22 { bad += 1; }
  q8 := pop(a8); if q8.a != 11 { bad += 2; }
  var a16: S16[] := [];
  var x16: S16; x16.a := 1; x16.b := 2; push(a16, x16); x16.a := 3; x16.b := 4; push(a16, x16);
  var q16: S16 := pop(a16); if q16.a != 3 || q16.b != 4 { bad += 4; }
  q16 := pop(a16); if q16.a != 1 || q16.b != 2 { bad += 8; }
  var a24: S24[] := [];
  var x24: S24; x24.a := 5; x24.b := 6; x24.c := 7; push(a24, x24); x24.a := 8; x24.b := 9; x24.c := 10; push(a24, x24);
  var q24: S24 := pop(a24); if q24.a != 8 || q24.b != 9 || q24.c != 10 { bad += 16; }
  q24 := pop(a24); if q24.a != 5 || q24.b != 6 || q24.c != 7 { bad += 32; }
  if len(a24) != 0 { bad += 64; }
  var ai: int64[] := [];
  push(ai, 40); push(ai, 50);
  if pop(ai) != 50 { bad += 128; }
  return bad;
}
LYX
for t in x86_64 arm64 riscv64; do
  case $t in arm64) run="$QEMU_ARM64";; riscv64) run="$QEMU_RISCV64";; *) run="";; esac
  if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP $t: kein Emulator (lib/qemu.sh)"; continue; fi
  if [ -n "$run" ] && ! command -v $run >/dev/null; then echo "SKIP $t: $run fehlt"; continue; fi
  if ! "$LYXC" --target=$t --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p_$t" >"$TMP/p_$t.log" 2>&1; then no "$t: uebersetzt" "$(grep -iE 'error|lyxc:' "$TMP/p_$t.log" | head -1)"; continue; fi
  ( ulimit -c 0; ulimit -v 4000000; cd "$TMP"; $run "$TMP/p_$t" ) >/dev/null 2>&1; rc=$?
  [ "$rc" = 0 ] && ok "$t: pop liefert die Struct-Elemente (8/16/24 Byte) in richtiger Reihenfolge" || no "$t: pop" "Fehlermaske/rc $rc"
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
