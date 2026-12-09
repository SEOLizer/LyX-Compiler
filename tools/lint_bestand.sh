#!/usr/bin/env bash
# tools/lint_bestand.sh — #2946: den Linter ueber die eigenen Quellen fahren
# und die Zahlen JE CODE ausgeben.
#
# Der Linter (src/frontend/linter.lyx) war vollstaendig gebaut und lief
# nirgends: `enableLint` steht in beiden Init-Pfaden auf false, im Makefile
# kam `--lint` nicht vor, in .github/ auch nicht. Die eigene Quelle war damit
# nie gelintet. Dieses Skript macht die Zahlen sichtbar; es macht
# AUSDRUECKLICH NOCH NICHTS ROT (#2946 Schritt 1 von 4) -- wer Schritt 4 vor
# Schritt 3 macht, bekommt ein Ziel, das ab Tag eins auf eine Stilregel zeigt.
#
# GRENZE DER MESSUNG, und sie ist gross: der Linter betritt keine
# Klassenmethode (#2958 -- `Lint()` steigt nicht in Mitglieder ab, und
# LNK_CLASS_DECL ist 7, waehrend der Parser 69 baut). Gezaehlt ueber src/:
# 3545 Methoden gegen 780 freie Funktionen. Die Zahlen unten decken also rund
# 18 % der Funktionen. Solange #2958 offen ist, ist dieses Ziel eine
# Sichtbarmachung und KEIN Abdeckungsnachweis.
#
# Mit WARN_ALL=1 kommen Stil- und Massregeln dazu (--warn-all, #2947).

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
cd "$ROOT" || exit 1

[ -x "$LYXC" ] || { echo "lint: kein Compiler unter $LYXC -- erst 'make bootstrap'" >&2; exit 1; }

SCHALTER="--lint-only"
[ "${WARN_ALL:-0}" = "1" ] && SCHALTER="--lint-only --warn-all"

QUELLEN="${QUELLEN:-$(ls src/*.lyx src/frontend/*.lyx src/backend/*.lyx src/std/*.lyx 2>/dev/null)}"

ALLE="$(mktemp)"; trap 'rm -f "$ALLE"' EXIT
GESAMT=0
for f in $QUELLEN; do
  # Der Linter schreibt auf stderr; Uebersetzungsfehler einer Unit ohne main
  # sind hier gleichgueltig, gelintet wird vor dem Codegen.
  ( ulimit -v 8000000; "$LYXC" "$f" $SCHALTER --std-path=. 2>&1 >/dev/null ) \
    | grep -E ' W[0-9]{3} ' >> "$ALLE" 2>/dev/null || true
done

GESAMT="$(wc -l < "$ALLE" | tr -d ' ')"
echo "lint: $GESAMT Warnung(en) ueber $(echo $QUELLEN | wc -w) Quelldatei(en)  [Schalter: $SCHALTER]"
if [ "$GESAMT" -gt 0 ]; then
  echo "lint: je Code --"
  grep -oE ' W[0-9]{3} ' "$ALLE" | tr -d ' ' | sort | uniq -c | sort -rn \
    | while read -r n c; do printf 'lint:   %-6s %5s\n' "$c" "$n"; done
  echo "lint: je Datei --"
  cut -d: -f1 "$ALLE" | sort | uniq -c | sort -rn | head -12 \
    | while read -r n d; do printf 'lint:   %5s  %s\n' "$n" "$d"; done
fi
echo "lint: Grenze -- Klassenmethoden werden NICHT geprueft (#2958), das sind 3545 von 4325 Funktionen in src/"
exit 0
