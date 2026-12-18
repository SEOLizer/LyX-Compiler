#!/usr/bin/env bash
# tests/alias_ir_3442_test.sh -- #3442: Alias-qualifizierter Aufruf `m.twice(21)`
# (`import mylib as m;`) auf dem IR-Weg (arm64, riscv64 unter qemu).
# Vorher: die Methodenaufloesung fand keinen Empfaengertyp und emittierte NICHTS;
# das Ergebnisregister blieb 0, ohne Meldung. x86 war richtig (42).
# Gemessen wird die WIRKUNG: der Wert 42 aus dem Erzeugnis. Eine Invariante
# (uebersetzt, laeuft) waere blind fuer genau diesen Defekt.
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
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

printf 'unit mylib;\npub fn twice(x: int64): int64 { return x * 2; }\n' > "$TMP/mylib.lyx"
cat > "$TMP/a.lyx" <<'EOF2'
import mylib as m;
import std.io;
fn main(): int64 {
  PrintStr(IntToStr(m.twice(21)));
  PrintStr("\n");
  return 0;
}
EOF2
SOLL="42"
for t in x86 arm64 riscv; do
  case $t in x86) tg=""; run=();; arm64) tg="--target=arm64"; run=("$QEMU_ARM64");; riscv) tg="--target=riscv64"; run=("$QEMU_RISCV64");; esac
  if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $tg a.lyx -o "$TMP/a_$t" ) >"$TMP/$t.log" 2>&1; then
    nok "[$t] uebersetzt nicht: $(grep -h -m1 -i error "$TMP/$t.log")"; continue
  fi
  aus="$( ( ulimit -v 400000; timeout 60 "${run[@]}" "$TMP/a_$t" ) 2>&1 | tr -d '\n')"
  if [ "$aus" = "$SOLL" ]; then ok "[$t] m.twice(21) = $aus"
  else nok "[$t] m.twice(21) = '$aus' statt $SOLL"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
