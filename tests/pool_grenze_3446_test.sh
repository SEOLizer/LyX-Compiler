#!/usr/bin/env bash
# tests/pool_grenze_3446_test.sh — #3446: Ueberschreitet ein pool-Block die Speichergrenze,
# endet das Programm mit einer Meldung (rc 1), nicht mit SIGSEGV (rc 139). Die Arena
# gibt ihren Speicher erst am Blockende frei, der Block haelt also alles bis dahin.
# Vorher gab _poolAlloc bei gescheitertem Nachschub 0 zurueck; StrNew schrieb dann auf
# Adresse 0.
# Gemessen wird die WIRKUNG am Lauf: unter der Grenze (4 Mio. Aufrufe zu 200 Byte =
# 832 MB, Grenze 700 MB) muss die Meldung kommen und rc 1 stehen; ohne Grenze und bei
# 1 Mio. Aufrufen unter derselben Grenze (208 MB) muss der Zaehler 1000000 ausgeben.
# Gegenprobe: x86_64 nativ, arm64 und riscv64 unter qemu (IR-Weg).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

# Schleife N-mal; N steht im Quelltext, damit dieselbe Datei beide Faelle abdeckt
erzeuge() {  # erzeuge <datei> <N>
  cat > "$1" <<EOF2
import std.io;
import std.alloc;
fn main(): int64 {
  var i: int64 := 0; var s: int64 := 0;
  pool {
    while (i < $2) { var p: pchar := StrNew(200); s := s + 1; i := i + 1; }
  }
  PrintInt(s); PrintLn("");
  return 0;
}
EOF2
}

baue() {  # baue <quelle> <ausgabe> <target|-> ; Rueckgabe 0 wenn lyxc durchlaeuft
  local tgt=""; [ "$3" != "-" ] && tgt="--target=$3"
  timeout 300 "$LYXC" --std-path="$ROOT" $tgt "$1" -o "$2" >"$2.log" 2>&1
}

# lauf <binary> <wrapper> <cap-KB>  -> setzt RC und AUS
lauf() {
  (ulimit -v "$3"; timeout 120 $2 "$1") >"$TMP/out" 2>"$TMP/err"
  RC=$?
  AUS="$(cat "$TMP/out")"
}

erzeuge "$TMP/gross.lyx" 4000000
erzeuge "$TMP/klein.lyx" 1000000

# Die Gegenmessung laeuft fuer jeden Weg: (name, target, wrapper)
pruefe() {  # pruefe <name> <target|-> <wrapper>
  local n="$1" t="$2" w="$3"
  if ! baue "$TMP/gross.lyx" "$TMP/gross_$n" "$t"; then nok "$n: gross uebersetzt nicht ($(head -1 "$TMP/gross_$n.log"))"; return; fi
  if ! baue "$TMP/klein.lyx" "$TMP/klein_$n" "$t"; then nok "$n: klein uebersetzt nicht"; return; fi
  lauf "$TMP/gross_$n" "$w" 700000
  if [ "$RC" = "1" ] && cat "$TMP/err" "$TMP/out" | grep >/dev/null -c "#3446"; then ok "$n: Grenze meldet, rc 1"
  else nok "$n: Grenze -- rc=$RC (erwartet 1 mit Meldung; SIGSEGV waere 139), Ausgabe: $(head -c 200 "$TMP/err" "$TMP/out")"; fi
  lauf "$TMP/klein_$n" "$w" 700000
  if [ "$RC" = "0" ] && [ "$AUS" = "1000000" ]; then ok "$n: 1 Mio. unter derselben Grenze laeuft durch"
  else nok "$n: klein -- rc=$RC Ausgabe '$AUS' (erwartet rc 0 und 1000000)"; fi
}

pruefe x86 - ""
pruefe arm64 arm64 "$QEMU_ARM64"
pruefe riscv64 riscv64 "$QEMU_RISCV64"

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
