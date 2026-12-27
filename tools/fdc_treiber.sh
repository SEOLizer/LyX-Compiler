#!/usr/bin/env bash
# tools/fdc_treiber.sh — #3766: prüft einen Kandidaten gegen die FDC-Testvektoren.
#
# Aufruf: fdc_treiber.sh <vektoren.jsonl> <kandidat> [argumente...]
#   <vektoren.jsonl>  Ausgabe von `fdc_referenz --fixtures`
# Der Kandidat liest auf stdin je Zeile NUR {"model":…,"id":…,"input":{…}}
# und schreibt je Vektor eine Zeile {"id":"…","result":{…}}. `result` trägt
# Felder, Reihenfolge und Schreibweise (ohne Leerraum) von `expected`.
# Die Reihenfolge der Zeilen ist frei.
#
# FDC_ARCHIV=<datei>: je Abweichung eine Zeile mit Eingabe, Soll, Ist und
# SHA-256 des Erzeugnisses (= <kandidat>) (#3775).
#
# Exit 0 alle richtig; 1 falsche Ergebnisse; 2 Lauf ungültig (fehlende,
# doppelte oder zusätzliche Ergebnisse, Kandidat mit rc != 0, Aufruffehler).
set -u
export LC_ALL=C
[ $# -ge 2 ] && [ -s "$1" ] || { echo "Aufruf: $0 <vektoren.jsonl> <kandidat> [argumente...]" >&2; exit 2; }
vek="$1"; shift
T="$(mktemp -d)" || exit 2; trap 'rm -rf "$T"' EXIT

sed 's/,"expected":.*$/}/' "$vek" > "$T/eingabe"
sed 's/^{"model":"[^"]*","id":\("[^"]*"\),.*,"expected":\(.*\)}$/{"id":\1,"result":\2}/' "$vek" | sort > "$T/soll"
"$@" < "$T/eingabe" > "$T/roh" || { echo "UNGUELTIG: Kandidat endet mit rc=$?" >&2; exit 2; }
sort "$T/roh" > "$T/ist"

ids() { sed 's/^{"id":\("[^"]*"\),.*$/\1/' "$1" | sort; }
ids "$T/soll" > "$T/soll.id"; ids "$T/ist" > "$T/ist.id"
if ! cmp -s "$T/soll.id" "$T/ist.id"; then
  uniq "$T/ist.id" > "$T/ist.u"
  echo "UNGUELTIG: fehlend=$(comm -23 "$T/soll.id" "$T/ist.u" | wc -l)" \
       "doppelt=$(uniq -d "$T/ist.id" | wc -l)" \
       "zusaetzlich=$(comm -13 "$T/soll.id" "$T/ist.u" | wc -l)" >&2
  exit 2
fi
falsch=$(comm -23 "$T/soll" "$T/ist" | wc -l)
if [ "$falsch" -ne 0 ]; then
  echo "FALSCH: $falsch von $(wc -l < "$T/soll")" >&2
  comm -23 "$T/soll" "$T/ist" | head -5 | sed 's/^/  soll: /' >&2
  if [ -n "${FDC_ARCHIV:-}" ]; then
    sha="$(sha256sum < "$1" | cut -d" " -f1)"
    comm -23 "$T/soll" "$T/ist" | while IFS= read -r z; do
      id="${z#*\"id\":\"}"; id="${id%%\"*}"
      printf '{"artifact_sha256":"%s","input":%s,"expected":%s,"actual":%s}\n' "$sha" \
        "$(grep -m1 -F "\"id\":\"$id\"" "$T/eingabe")" "$z" "$(grep -m1 -F "\"id\":\"$id\"" "$T/ist")"
    done > "$FDC_ARCHIV"
  fi
  exit 1
fi
echo "OK: $(wc -l < "$T/soll") Ergebnisse richtig"
