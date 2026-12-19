#!/usr/bin/env bash
# tests/spezkatalog_test.sh -- #3494: Waechter ueber den Katalog
# Sprachregel -> Nachweis (tests/spezifikationskatalog.tsv).
#
# Rot, wenn: eine Regel aus ebnf.md (Nichtterminal, Zeile aus 20.1/20.3,
# Abschnitt 20.0) fehlt; eine Zeile keine Regel mehr hat; der Regeltext sich
# geaendert hat (Spalte hash -- dann den Nachweis pruefen und den neuen Hash
# eintragen; das ist eine Erinnerung, KEINE Spezifikationsmutation: ob der
# Test an der Regel haengt, zeigt der Hash nicht); eine Zelle leer ist,
# `entfaellt` ohne Grund steht, ein Verweis `datei#marke` ins Leere zeigt oder
# `ungueltig` belegt ist ohne angenommenen Gegenfall (`gueltig`/`grenz`).
# LUECKE ist offen, aber nicht rot; XFAIL: ist eine bekannte Abweichung.
#
# Aufruf: spezkatalog_test.sh [ebnf.md katalog.tsv]
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

pruefe() { # ebnf, katalog
  python3 -I "$ROOT/tests/lib/ebnf_regeln.py" "$1" --namen > "$TMP/namen" || return 1
  python3 -I - "$TMP/namen" "$2" "$ROOT" <<'PY'
import os, re, sys
namen = dict(l.rstrip('\n').split('\t') for l in open(sys.argv[1], encoding='utf-8'))
spalten = ['gueltig', 'ungueltig', 'grenz', 'diagnose', 'ausfuehrung']
zeilen = [l.rstrip('\n').split('\t') for l in open(sys.argv[2], encoding='utf-8') if not l.startswith('#')]
fehler, gesehen, luecken, inhalt = [], set(), dict.fromkeys(spalten, 0), {}
abweichend = 0
for z in zeilen:
    if len(z) != 7:
        fehler.append('SPALTEN %s: %d statt 7' % (z[0], len(z))); continue
    name = z[0]
    if name in gesehen: fehler.append('DOPPELT %s' % name)
    gesehen.add(name)
    if name not in namen: fehler.append('VERALTET %s: nicht (mehr) in ebnf.md' % name); continue
    if z[1] != namen[name]: fehler.append('REGELTEXT GEAENDERT %s: Nachweis pruefen, dann in Spalte 2 %s durch %s ersetzen' % (name, z[1], namen[name]))
    belegt = lambda c: c not in ('LUECKE',) and not c.startswith('entfaellt:')
    if belegt(z[3]) and not all(r.startswith('XFAIL:') for r in z[3].split(',')) and not (belegt(z[2]) or belegt(z[4])):
        fehler.append('OHNE GEGENFALL %s' % name)
    for spalte, zelle in zip(spalten, z[2:]):
        if 'XFAIL:' in zelle: abweichend += 1
        if zelle == 'LUECKE': luecken[spalte] += 1
        elif zelle.startswith('entfaellt:'):
            if not zelle[10:].strip(): fehler.append('OHNE GRUND %s/%s' % (name, spalte))
        elif not zelle.strip(): fehler.append('LEER %s/%s' % (name, spalte))
        else:
            for ref in zelle.split(','):
                ref = ref.removeprefix('XFAIL:')
                pfad, _, marke = ref.partition('#')
                voll = os.path.join(sys.argv[3], pfad)
                if not os.path.isfile(voll): fehler.append('DATEI FEHLT %s/%s: %s' % (name, spalte, pfad)); continue
                if not marke: continue
                if pfad not in inhalt: inhalt[pfad] = open(voll, encoding='utf-8', errors='replace').read()
                # Marke als ganzes Wort in einer Zeile, die kein Kommentar ist
                if not re.search(r'(?m)^(?!\s*#).*(?<![\w.-])%s(?![\w-]|\.\w)' % re.escape(marke), inhalt[pfad]):
                    fehler.append('MARKE FEHLT %s/%s: %s' % (name, spalte, ref))
for n in sorted(set(namen) - gesehen): fehler.append('FEHLT %s -- Zeile: %s' % (n, '\t'.join([n, namen[n]] + ['LUECKE'] * 5)))
for f in fehler: print(f)
print('Regeln %d, XFAIL-Zellen %d, Luecken %s' % (len(namen), abweichend, ' '.join('%s=%d' % (s, luecken[s]) for s in spalten)))
sys.exit(1 if fehler else 0)
PY
}

if [ $# -eq 2 ]; then pruefe "$1" "$2"; exit; fi

E="$ROOT/docs/ebnf.md"; K="$ROOT/tests/spezifikationskatalog.tsv"; FAIL=0
if pruefe "$E" "$K"; then echo "PASS katalog"; else echo "FAIL katalog"; FAIL=1; fi

# Gegenprobe: jeder kuenstliche Fehler muss mit SEINER Meldung rot werden.
gegen() { # name, ebnf, katalog, meldung
  if out="$(pruefe "$2" "$3")"; then echo "FAIL gegenprobe $1: gruen"; FAIL=1
  elif grep -q "^$4" <<<"$out"; then echo "PASS gegenprobe $1"
  else echo "FAIL gegenprobe $1: $(head -n3 <<<"$out")"; FAIL=1; fi
}
grep -v "^IfStmt	" "$K" > "$TMP/k1"; gegen zeile-fehlt "$E" "$TMP/k1" "FEHLT IfStmt"
sed 's|tests/spezifikation_test.sh#IfStmt.gueltig|tests/gibt_es_nicht.sh#x|' "$K" > "$TMP/k2"; gegen datei-fehlt "$E" "$TMP/k2" "DATEI FEHLT"
sed 's|#IfStmt.gueltig|#IfStmt.umbenannt|' "$K" > "$TMP/k3"; gegen marke-fehlt "$E" "$TMP/k3" "MARKE FEHLT"
{ cat "$E"; printf '\n```ebnf\nNeueRegel = "neu" ;\n```\n'; } > "$TMP/e1"; gegen neues-nichtterminal "$TMP/e1" "$K" "FEHLT NeueRegel"
awk -F'\t' 'BEGIN{OFS=FS} $1=="IfStmt"{$3="LUECKE";$5="LUECKE"} 1' "$K" > "$TMP/k4"; gegen ohne-gegenfall "$E" "$TMP/k4" "OHNE GEGENFALL IfStmt"
# geaenderter Regeltext
sed 's|^SwitchCase          = "case" ConstExpr ":" Block ;|SwitchCase          = "case" ConstExpr ":" { Statement } ;|' "$E" > "$TMP/e2"
gegen regel-geaendert "$TMP/e2" "$K" "REGELTEXT GEAENDERT SwitchCase"
exit $FAIL
