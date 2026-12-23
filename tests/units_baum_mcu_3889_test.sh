#!/usr/bin/env bash
# tests/units_baum_mcu_3889_test.sh -- #3889: die Benutzungsprobe von
# tools/lyu_baum_pruefen.sh gelingt fuer die Mikrocontroller-Baeume arm_cm und
# xtensa. Vorher: std.io aus dem Baum rief PrintFloat ("Builtin-ID 9 wird nicht
# behandelt"), `make units-baeume` endete rot.
#
# Gemessen wird am PRUEFER selbst gegen einen Kleinbaum (io, text, error) --
# die Fehlliste (alle anderen Units) interessiert hier nicht, nur die Stufe
# "Benutzung". Dazu die Ausnahmelisten: beide nennen genau die zwei Units.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

for paar in "arm_cm arm-cm4" "xtensa esp32"; do
  set -- $paar; baum="$1"; ziel="$2"
  mkdir -p "$TMP/$baum/std"
  for u in io text error; do
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=$ziel --with-objcode --compile-unit std/$u.lyx -o "$TMP/$baum/std/$u.lyu") >"$TMP/log" 2>&1 \
      || nok "$baum: std.$u uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"
  done
  LYU_BAUM="$TMP/$baum" bash "$ROOT/tools/lyu_baum_pruefen.sh" "$baum" "--target=$ziel" >"$TMP/$baum.out" 2>&1
  if grep -q "Benutzung -- eine Uebersetzung gegen den Baum gelingt" "$TMP/$baum.out"; then ok "$baum: Benutzungsprobe gelingt"
  else nok "$baum: Benutzungsprobe: $(grep -A2 'FEHLER eine' "$TMP/$baum.out" | tr '\n' ' ')"; fi
  liste="$ROOT/tools/dist_units_ausnahmen_$baum.txt"
  n="$(grep -c '^std/' "$liste" 2>/dev/null)"
  if [ "$n" = 2 ] && grep -q '^std/safety.lyx ' "$liste" && grep -q '^std/security_ext_x86.lyx ' "$liste"; then ok "$baum: Ausnahmeliste"; else nok "$baum: Ausnahmeliste ($n Eintraege)"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
