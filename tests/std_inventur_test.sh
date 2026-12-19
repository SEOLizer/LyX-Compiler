#!/usr/bin/env bash
# tests/std_inventur_test.sh -- #3501: Waechter ueber tests/std-inventur.tsv
# (je std-Unit die Art des Nachweises).
#
# Art: Referenz (fremde Umsetzung rechnet nach), Vektoren (veroeffentlichte
# Pruefwerte einer Norm), Eigenschaften (nur Rundlauf/Invarianten),
# ungesichtet (Tests importieren die Unit, Art nicht geprueft), keiner.
#
# Rot, wenn: eine Unit unter std/ keine Zeile hat; eine Zeile keine Unit mehr
# hat; eine belegte Art keinen Test nennt; ein genannter Test fehlt oder die
# Unit weder direkt noch ueber eine Import-Stufe erreicht.
#
# Aufruf: std_inventur_test.sh [wurzel inventur.tsv]
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pruefe() { # wurzel, inventur
  python3 -I - "$1" "$2" <<'PY'
import glob, os, re, sys, collections
wurzel, tsv = sys.argv[1], sys.argv[2]
units = {p[len(wurzel)+1:-4].replace('/', '.') for p in glob.glob(wurzel + '/std/**/*.lyx', recursive=True)}
fehler, gesehen, zahl = [], set(), collections.Counter()
def importe(p):
    return set(re.findall(r'\bimport\s+(std(?:\.\w+)+)', open(p, errors='replace').read()))
def erreicht(p):  # direkt oder ueber eine Stufe (std.math leitet an std.libm)
    s = importe(p)
    for x in list(s):
        q = os.path.join(wurzel, x.replace('.', '/') + '.lyx')
        if os.path.isfile(q): s |= importe(q)
    return s
for l in open(tsv, encoding='utf-8'):
    if l.startswith('#'): continue
    z = l.rstrip('\n').split('\t')
    if len(z) != 3: fehler.append('SPALTEN %s' % z[0]); continue
    u, art, tests = z
    if u in gesehen: fehler.append('DOPPELT %s' % u)
    gesehen.add(u)
    if u not in units: fehler.append('VERALTET %s: keine Unit' % u); continue
    zahl[art] += 1
    if art in ('keiner', 'ungesichtet'):
        if tests != '-': fehler.append('TEST OHNE ART %s' % u)
        continue
    if art not in ('Referenz', 'Vektoren', 'Eigenschaften'): fehler.append('ART %s: %s' % (u, art)); continue
    for t in tests.split(','):
        p = os.path.join(wurzel, t)
        if not os.path.isfile(p): fehler.append('TEST FEHLT %s: %s' % (u, t))
        elif u not in erreicht(p):
            fehler.append('KEIN IMPORT %s: %s' % (u, t))
for u in sorted(units - gesehen): fehler.append('FEHLT %s' % u)
for f in fehler: print(f)
print('Units %d: %s' % (len(units), ' '.join('%s=%d' % x for x in sorted(zahl.items()))))
sys.exit(1 if fehler else 0)
PY
}

if [ $# -eq 2 ]; then pruefe "$1" "$2"; exit; fi

I="$ROOT/tests/std-inventur.tsv"; FAIL=0
if pruefe "$ROOT" "$I"; then echo "PASS inventur"; else echo "FAIL inventur"; FAIL=1; fi

gegen() { # name, wurzel, inventur, meldung
  if out="$(pruefe "$2" "$3")"; then echo "FAIL gegenprobe $1: gruen"; FAIL=1
  elif grep -q "^$4" <<<"$out"; then echo "PASS gegenprobe $1"
  else echo "FAIL gegenprobe $1: $(head -n3 <<<"$out")"; FAIL=1; fi
}
# neue Unit ohne Eintrag: Baum aus Verweisen plus eine Datei
mkdir -p "$TMP/w/std"; cp -rs "$ROOT/std/." "$TMP/w/std/"; ln -s "$ROOT/tests" "$TMP/w/tests"
: >"$TMP/w/std/neue_unit.lyx"; gegen neue-unit "$TMP/w" "$I" "FEHLT std.neue_unit"
{ cat "$I"; printf 'std.gibt_es_nicht\tkeiner\t-\n'; } >"$TMP/i1"; gegen veraltet "$ROOT" "$TMP/i1" "VERALTET std.gibt_es_nicht"
sed 's|^std\.sort\t.*|std.sort\tReferenz\ttests/gibt_es_nicht.lyx|' "$I" >"$TMP/i2"; gegen test-fehlt "$ROOT" "$TMP/i2" "TEST FEHLT std.sort"
sed 's|^std\.sort\t.*|std.sort\tReferenz\ttests/lyx-units-fuzz/bits_fuzz.lyx|' "$I" >"$TMP/i3"; gegen kein-import "$ROOT" "$TMP/i3" "KEIN IMPORT std.sort"
exit $FAIL
