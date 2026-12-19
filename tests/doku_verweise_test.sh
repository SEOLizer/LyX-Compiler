#!/usr/bin/env bash
# tests/doku_verweise_test.sh — #2957, Teil 3.
#
# Prueft, dass jede in einer Markdown-Datei genannte Repo-Datei existiert.
# Anlass: `docs/COMPILER_MANUAL.md` nannte `AGENTS.md` und `selfhosted.md`, beide
# gibt es nicht — von zwei geprueften Verweisen waren zwei tot (der erste Fall
# war `aerospace-todo.md`, #2937). Ein toter Verweis in der Doku kostet den
# Leser den Weg und faellt sonst nie auf.
#
# Erfasst werden zwei Schreibweisen: `**name.md**` (die Form der
# Verweislisten in docs/COMPILER_MANUAL.md und docs/USER_GUIDE.md) und
# `[text](pfad.md)`. Gesucht wird relativ zur nennenden Datei, im
# Wurzelverzeichnis und in `docs/`.
#
# Ausgenommen sind `CHANGELOG.md` und `work/**`: das sind Rueckblicke und
# Standvermerke, die einen ZEITPUNKT nennen, und die Projektregeln halten
# historische Angaben ausdruecklich stehen.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

python3 - <<'PY'
import os, re, subprocess, sys

aus = re.compile(r'^(CHANGELOG\.md$|work/|jetbrains-aurum-plugin/)')
mds = [p for p in subprocess.run(['git','ls-files','*.md'], capture_output=True, text=True,
                                 check=True).stdout.split('\n')
       if p and not aus.match(p)]

def vorhanden(ref, d):
    for k in (ref, os.path.join(d, ref), os.path.join('docs', ref)):
        if os.path.exists(k):
            return True
    return False

tot = []
for m in mds:
    d = os.path.dirname(m)
    txt = open(m, encoding='utf-8', errors='replace').read()
    refs = set()
    for mo in re.finditer(r'\*\*([A-Za-z0-9_.\-]+\.(?:md|lyx|sh))\*\*', txt):
        refs.add(mo.group(1))
    for mo in re.finditer(r'\]\(([^)#\s]+\.(?:md|lyx|sh))\)', txt):
        r = mo.group(1)
        if r.startswith(('http://', 'https://', '/')):
            continue
        refs.add(r)
    for r in sorted(refs):
        if not vorhanden(r, d):
            tot.append((m, r))

print(f"{len(mds)} Markdown-Dateien geprueft")
if tot:
    for m, r in tot:
        print(f"FAIL {m}: nennt '{r}' -- die Datei gibt es nicht")
    print()
    print(f"--- 0 PASS, {len(tot)} FAIL")
    sys.exit(1)
print("PASS jeder in *.md genannte Dateiname existiert")
print()
print("--- 1 PASS, 0 FAIL")
PY
