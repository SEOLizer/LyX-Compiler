#!/usr/bin/env bash
# tests/edp_abnahme_m2_3764_test.sh -- #3764: Abnahme M2. Die Matrizen fuer
# Invalidierung, Zielprofile und Verhaltensvergleich stehen in ihren Tests; hier
# die Kennzahl Wiederverwendung gegen Neupruefung.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null && command -v git >/dev/null || { echo "HINWEIS: python3/git fehlt, M2-Abnahme nicht gelaufen"; exit 0; }
FAIL=0
for t in evidence_graph_3760 edp_portable_3761 edp_compare_3763; do
  if LYXC="$LYXC" timeout 1800 bash "$ROOT/tests/${t}_test.sh"; then echo "PASS $t"; else echo "FAIL $t"; FAIL=1; fi
done
ist="$(LYXC="$LYXC" timeout 900 bash "$ROOT/tools/edp_wiederverwendung.sh")"
soll='ohne Aenderung: Summe: 8 wiederverwendbar, 0 neu bewertet, 0 neu zu pruefen
Kommentar: Summe: 8 wiederverwendbar, 0 neu bewertet, 0 neu zu pruefen
ein Helfer: Summe: 4 wiederverwendbar, 0 neu bewertet, 4 neu zu pruefen
eine Vertragsfunktion: Summe: 7 wiederverwendbar, 0 neu bewertet, 1 neu zu pruefen
Konstante: Summe: 0 wiederverwendbar, 0 neu bewertet, 8 neu zu pruefen'
if [ "$ist" = "$soll" ]; then echo "PASS Wiederverwendung"; else echo "FAIL Wiederverwendung:"; echo "$ist"; FAIL=1; fi
exit $FAIL
