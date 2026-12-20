#!/usr/bin/env bash
# tests/riscv_so_shndx_test.sh — #3626: die Exporte einer riscv64-.so tragen
# als st_shndx den Index des Abschnitts, der den Code enthaelt (.text, SHF_EXECINSTR).
# Bis 1.3.8B stand dort 1 = .riscv.attributes: ld linkt, strengere Werkzeuge
# nicht. Gemessen am Erzeugnis mit readelf, nicht an der Lyx-Ausgabe.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

command -v readelf >/dev/null 2>&1 || { echo "FAIL readelf fehlt -- Erzeugnis NICHT gemessen"; exit 1; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/e.lyx" <<'EOS'
@export
fn e_ok(a: int64, b: int64): int64 { return a + b; }
fn main(): int64 { return 0; }
EOS
(cd "$T" && "$LYXC" --target=riscv64 --shared e.lyx --std-path="$ROOT" -o liblyx.so) >"$T/log" 2>&1; rc=$?
if [ $rc != 0 ] || [ ! -s "$T/liblyx.so" ]; then nok "riscv64 --shared baut nicht (rc=$rc): $(grep -m1 error "$T/log")"; exit 1; fi

# Index des Exports aus dem dynamischen Symbol
ndx="$(readelf -sW "$T/liblyx.so" | awk '$8=="e_ok"{print $7}')"
# Name und Flags des Abschnitts an diesem Index
sec="$(readelf -SW "$T/liblyx.so" | grep -E "^ *\[ *${ndx}\]")"
if [ -n "$ndx" ] && [ "$ndx" -ge 1 ] 2>/dev/null && grep -qE '\.text[[:space:]]' <<<"$sec" && grep -q 'AX' <<<"$sec"; then
  ok "e_ok zeigt auf .text (Index $ndx, ausfuehrbar)"
else nok "e_ok: st_shndx=$ndx, Abschnitt: $sec"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
