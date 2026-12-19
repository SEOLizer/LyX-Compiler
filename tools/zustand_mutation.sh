#!/usr/bin/env bash
# tools/zustand_mutation.sh — Abnahme zu #3507: einen Compiler mit Fehler beim
# Umkopieren waehrend des Array-Wachstums bauen (x86: letztes Element fehlt; IR-Weg:
# erstes Wort fehlt) und belegen, dass tools/zustandstest.sh ihn auf jedem Ziel
# meldet. Arbeitet auf einer Kopie, der Baum bleibt unberuehrt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cp -r "$ROOT/src" "$ROOT/std" "$TMP/"
sed -i '/\/\/ imul rcx, rcx, st  (count in bytes = len \* st)/i\    self.cg_e8(0x48); self.cg_e8(0xFF); self.cg_e8(0xC9); // MUTANT dec rcx' "$TMP/src/codegen_x86.lyx"
sed -i 's/self\.irAddInstrDirect(IRO_STORE_LOCAL, pvJ, c0, -1, 0);/self.irAddInstrDirect(IRO_STORE_LOCAL, pvJ, c1, -1, 0); \/\/ MUTANT/' "$TMP/src/ir_lower.lyx"
for f in codegen_x86 ir_lower; do
  [ "$(grep -c MUTANT "$TMP/src/$f.lyx")" = 1 ] || { echo "FAIL Ankerstelle in src/$f.lyx nicht (genau einmal) gefunden"; exit 1; }
done
(cd "$TMP" && "$LYXC" --std-path="$TMP" src/lyxc.lyx -o "$TMP/mutant") >"$TMP/log" 2>&1 ||
  { echo "FAIL Mutant uebersetzt nicht"; grep -m3 -i error "$TMP/log"; exit 1; }
FAIL=0
for z in ${ZUSTAND_ZIELE:-x86 arm64 riscv}; do
  if out="$(LYXC="$TMP/mutant" ZUSTAND_ZIELE=$z ZUSTAND_SAATEN="${ZUSTAND_SAATEN:-1}" bash "$ROOT/tools/zustandstest.sh")" ||
     ! grep -q "^FAIL saat=.* $z (rc=" <<<"$out"; then
    echo "FAIL $z: Mutant nicht erkannt"; echo "$out"; FAIL=1
  else echo "PASS $z: Mutant erkannt: $(grep -m1 '^FAIL' <<<"$out" | cut -c1-200)"; fi
done
exit $FAIL
