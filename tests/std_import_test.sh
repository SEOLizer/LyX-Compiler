#!/usr/bin/env bash
# tests/std_import_test.sh — #1272: jede Unit der Standardbibliothek muss
# importierbar sein.
#
# Warum es diese Pruefung gibt: zwischen "die Bibliothek baut" und "die Unit
# ist benutzbar" klafft eine Luecke. Die Units werden beim Bauen nie einzeln
# uebersetzt, ein Fehler IN einer Unit faellt daher erst dem ersten Anwender
# auf — und der haelt ihn fuer seinen eigenen. So blieben 19 Units unbemerkt
# unbenutzbar, darunter die komplette std.svg-Familie mit 114 oeffentlichen
# Funktionen; die Ursachen waren durchweg ein fehlender Cast oder ein
# fehlender Import.
#
# Dieselbe Bauart wie test_coverage_test.sh (#1112) und
# lyxc_guard_coverage_test.sh (#1294): eine Eigenschaft, die niemand prueft,
# verrottet.
#
# Je Unit eine Uebersetzung — das ist der Preis dafuer, dass die Pruefung genau
# das misst, was der Anwender tut, und daran aendert sich hier nichts.
#
# Was sich geaendert hat (1.2.56C): die Uebersetzungen laufen nebenlaeufig.
# Gemessen am 2026-12-03 war dieser Test mit 77,7 s der fuenftteuerste des
# Ziels `test`, und die Zeit lag vollstaendig in der seriellen Schleife: die
# rund 500 Uebersetzungen sind voneinander unabhaengig, jede liest nur die
# Bibliothek und schreibt in ihre eigene Datei. Sie schrieben allerdings alle
# in DIESELBE Datei ($TMP/u.lyx) -- nebenlaeufig waere das stille Fehlfunktion
# gewesen, darum bekommt jede Unit jetzt ihr eigenes Verzeichnis.
#
# Das Urteil ist unveraendert: rot, sobald eine Unit sich nicht importieren
# laesst; die Meldung nennt weiter Unit und erste Fehlerzeile.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
# Der Kindaufruf (--eine) erbt TMP ueber die Umgebung und darf es nicht
# loeschen -- nur der Elternlauf raeumt auf.
if [ -n "${TMP:-}" ] && [ "${1:-}" = "--eine" ]; then
  :
else
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fi

JOBS="${STD_IMPORT_JOBS:-$(nproc)}"

# Eine Unit pruefen. Eigenes Verzeichnis je Aufruf, damit die Nebenlaeufigkeit
# nichts teilt. Ergebnis als eine Zeile nach $TMP/ergebnis.tsv:
#   <gut|rot>\t<unit>\t<erste Fehlerzeile>
pruefe_eine() {
  local unit="$1"
  local d="$TMP/u-$unit"
  mkdir -p "$d"
  printf 'import %s;\nfn main(): int64 { return 0; }\n' "$unit" > "$d/u.lyx"
  if "$LYXC" --std-path="$ROOT" "$d/u.lyx" -o "$d/u" > "$d/e.txt" 2>&1; then
    printf 'gut\t%s\t\n' "$unit" >> "$TMP/ergebnis.tsv"
  else
    printf 'rot\t%s\t%s\n' "$unit" "$(grep -iE 'error' "$d/e.txt" | head -1)" >> "$TMP/ergebnis.tsv"
  fi
  rm -rf "$d"
}

if [ "${1:-}" = "--eine" ]; then pruefe_eine "$2"; exit 0; fi

: > "$TMP/ergebnis.tsv"
find "$ROOT/std" -name '*.lyx' | sort | while IFS= read -r f; do
  rel="${f#$ROOT/}"
  printf '%s\n' "$(echo "${rel%.lyx}" | tr '/' '.')"
done > "$TMP/units.txt"

soll=$(grep -c . "$TMP/units.txt")
TMP="$TMP" ROOT="$ROOT" LYXC="$LYXC" \
  xargs -a "$TMP/units.txt" -P "$JOBS" -I{} bash "$0" --eine {}

PASS=$(awk -F'\t' '$1=="gut"' "$TMP/ergebnis.tsv" | wc -l)
FAIL=$(awk -F'\t' '$1=="rot"' "$TMP/ergebnis.tsv" | wc -l)
rot=$(awk -F'\t' '$1=="rot" {printf "\n  %s :: %s", $2, $3}' "$TMP/ergebnis.tsv")

# Soll gegen Ist: eine Unit, deren Ergebnis fehlt, hat NICHT geurteilt und darf
# nicht als bestanden zaehlen. Ohne diese Pruefung waere jeder verlorene
# Nebenlaeufer eine stille Luecke -- und die Meldung "alle Units sind
# importierbar" waere gruen ueber den Ausschnitt, der angekommen ist.
ist=$((PASS+FAIL))
if [ "$ist" -ne "$soll" ]; then
  echo "FAIL $soll Units angestossen, aber nur $ist Ergebnisse protokolliert"
  echo "  Die fehlenden sind weder gruen noch rot -- sie haben nicht geurteilt."
  FAIL=$((FAIL + soll - ist))
fi

if [ "$FAIL" -eq 0 ]; then
  echo "PASS alle $PASS Units der Standardbibliothek sind importierbar"
else
  echo "FAIL $FAIL von $((PASS+FAIL)) Units lassen sich nicht importieren:$rot"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
