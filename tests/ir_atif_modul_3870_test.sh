#!/usr/bin/env bash
# tests/ir_atif_modul_3870_test.sh -- #3870: `@if (...) { fn ... }` auf Modulebene
# auf dem IR-Weg (arm64, riscv64). Vorher blieb der Block ein einzelner Knoten
# der Deklarationskette: jeder Aufruf einer darin definierten `fn` von AUSSERHALB
# endete in "unbekannter Name im Aufruf" (std/process.lyx: _pxAktiv).
#   A. WIRKUNG unter qemu: Aufruf von ausserhalb, gewaehlter Zweig (@else),
#      verschachteltes @if, Modulvariable im Block.
#   B. Gegenseite: eine `fn` des NICHT gewaehlten Zweigs bleibt unbekannt.
#   C. std/process.lyx uebersetzt als Unit auf arm64, riscv64, windows-arm64.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/w.lyx" <<'LYX'
@if (TARGET_WINDOWS == 1) {
  fn wahl(): int64 { return 1000; }
} @else {
  var zaehler: int64 := 5;
  fn wahl(): int64 { zaehler := zaehler + 1; return 30 + zaehler; }
  @if (TARGET_WINDOWS == 0) {
    fn innen(): int64 { return 100; }
  }
}
fn main(): int64 {
  return wahl() + innen() - 100 - 36 + 42 - 5 + 5 - 5;
}
LYX
# wahl() = 30 + 6 = 36; 36 + 100 - 100 - 36 + 42 - 5 + 5 - 5 = 37  -> Soll 37
cat > "$TMP/tot.lyx" <<'LYX'
@if (TARGET_WINDOWS == 1) {
  fn nurwin(): int64 { return 1; }
}
fn main(): int64 { return nurwin(); }
LYX
for t in arm64 riscv64; do
  case $t in arm64) run="$QEMU_ARM64";; riscv64) run="$QEMU_RISCV64";; esac
  if ( cd "$TMP" && "$LYXC" --std-path="$ROOT" --target=$t w.lyx -o w_$t ) >"$TMP/w.log" 2>&1; then
    ( ulimit -v 4000000; timeout 30 $run "$TMP/w_$t" ); rc=$?
    if [ "$rc" -eq 37 ]; then ok "[$t] Aufruf von ausserhalb, @else, verschachtelt, Modulvariable: rc 37"; else nok "[$t] rc $rc statt 37"; fi
  else nok "[$t] uebersetzt nicht: $(grep -E '^(lyxc:|error)' "$TMP/w.log" | head -2)"; fi
  if ( cd "$TMP" && "$LYXC" --std-path="$ROOT" --target=$t tot.lyx -o tot_$t ) >"$TMP/tot.log" 2>&1; then nok "[$t] fn des toten Zweigs ist aufrufbar"
  elif grep -q "undefined function 'nurwin'" "$TMP/tot.log"; then ok "[$t] fn des toten Zweigs bleibt unbekannt"
  else nok "[$t] tote fn: andere Meldung: $(head -2 "$TMP/tot.log")"; fi
done
for t in arm64 riscv64 windows-arm64; do
  if ( cd "$ROOT" && "$LYXC" --std-path=. --target=$t --with-objcode --compile-unit std/process.lyx -o "$TMP/p_$t.lyu" ) >"$TMP/p.log" 2>&1; then ok "[$t] std/process.lyx uebersetzt als Unit"
  else nok "[$t] std/process.lyx: $(grep -E '^(lyxc:|error)' "$TMP/p.log" | head -2)"; fi
done
echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
