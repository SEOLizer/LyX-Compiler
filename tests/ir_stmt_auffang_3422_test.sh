#!/usr/bin/env bash
# tests/ir_stmt_auffang_3422_test.sh — #3422: ir_lower.lowerStmt verwarf einen Anweisungsknoten ohne
# Zweig STILL. Jetzt bricht der Auffangzweig laut ab. Gemessen: (a) der einzige im Bestand
# (tests/ + examples/, Sweep ueber 1411 Dateien, arm64) vorkommende Fall -- `@energy(N);` als
# Anweisung -- wird weiter uebersetzt UND laeuft (arm64, riscv64 unter qemu, Ausgabe OK);
# (b) die Quelle traegt den lauten Zweig (Anweisungsknoten ohne Senkung sind aus Quelltext nicht
# herstellbar, die Abweisung selbst ist damit nur am Quelltext pruefbar).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
for t in arm64 riscv64; do
  case $t in arm64) run="$QEMU_ARM64";; *) run="$QEMU_RISCV64";; esac
  if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP $t: kein Emulator (lib/qemu.sh)"; continue; fi
  command -v $run >/dev/null || { echo "SKIP $t: $run fehlt"; continue; }
  if "$LYXC" --target=$t --std-path="$ROOT" "$ROOT/tests/snapshot/27_energy_stmt.lyx" -o "$TMP/e_$t" >"$TMP/e_$t.log" 2>&1; then
    out=$( ( ulimit -c 0; cd "$TMP"; timeout 60 $run "$TMP/e_$t" ) 2>&1 )
    [ "$out" = "OK" ] && ok "$t: @energy(N); als Anweisung uebersetzt und laeuft" || no "$t: Lauf" "Ausgabe [$out]"
  else no "$t: uebersetzt nicht" "$(grep -i error "$TMP/e_$t.log" | head -1)"; fi
done
grep -q "Anweisung ohne Senkung" "$ROOT/src/ir_lower.lyx" && ok "lowerStmt hat den lauten Auffangzweig" || no "Auffangzweig" "fehlt in ir_lower.lyx"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
