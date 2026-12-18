# tests/lib/ebnf_regeln.py -- DIE Extraktion der Nichtterminale aus ebnf.md.
# Genutzt von ebnf_struktur_test.sh (Befunde) und spezkatalog_test.sh (--namen).
# Zwei Extraktoren, die sich widersprechen, waeren eine zweite Aufzaehlung.
import re, sys
src = open(sys.argv[1], encoding='utf-8').read().splitlines()
AUSNAHMEN = {'Program'}                      # Startregel: niemand referenziert sie

bloecke, cur, start = [], None, 0
for i, l in enumerate(src, 1):
    if l.strip() == '```ebnf':
        cur, start = [], i
    elif l.strip() == '```' and cur is not None:
        bloecke.append((start, cur)); cur = None
    elif cur is not None:
        cur.append((i, l))

befunde = []
defs, refs = {}, {}
for start, blk in bloecke:
    tiefe = 0
    for ln, l in blk:
        pos = 0
        while pos < len(l):
            o, c = l.find('(*', pos), l.find('*)', pos)
            if o == -1 and c == -1:
                break
            if o != -1 and (c == -1 or o < c):
                if tiefe > 0:
                    befunde.append("SCHACHTELUNG Zeile %d: `(*` im Kommentar -- "
                                   "ISO-EBNF-Kommentare schachteln nicht, der "
                                   "aeussere endet am ersten `*)`" % ln)
                tiefe += 1; pos = o + 2
            else:
                tiefe -= 1; pos = c + 2
                if tiefe < 0:
                    befunde.append("ZUVIEL-ZU Zeile %d: `*)` ohne offenen Kommentar" % ln)
                    tiefe = 0
    if tiefe != 0:
        befunde.append("KLAMMER Block ab Zeile %d: Kommentartiefe %+d am Blockende" % (start, tiefe))

    text = '\n'.join(l for _, l in blk)
    nummer = {}
    pos = 0
    for ln, l in blk:
        nummer[pos] = ln; pos += len(l) + 1
    def zeile(off):
        k = max((p for p in nummer if p <= off), default=0)
        return nummer[k]
    # Kommentare, Zeichenketten und ?...?-Platzhalter tragen keine Namen.
    # REIHENFOLGE: erst Zeichenketten, dann die ?...?-Platzhalter. Umgekehrt
    # paart `"?"` (in PipeArgList) mit dem naechsten `?` irgendwo spaeter und
    # loescht alles dazwischen -- in der ersten Fassung dieses Pruefers
    # verschwand so die Definition von NullCoalesceExpr, und der Pruefer
    # meldete sie als undefiniert. Werkzeug vor der Diagnose pruefen.
    sauber = re.sub(r'\(\*.*?\*\)', lambda m: ' ' * len(m.group(0)), text, flags=re.S)
    sauber = re.sub(r'"[^"\n]*"|\'[^\'\n]*\'', lambda m: ' ' * len(m.group(0)), sauber)
    sauber = re.sub(r'\?[^?\n]*\?', lambda m: ' ' * len(m.group(0)), sauber)
    for m in re.finditer(r'(?m)^([A-Za-z_][A-Za-z0-9_]*)\s*=', sauber):
        defs.setdefault(m.group(1), []).append(zeile(m.start()))
    for m in re.finditer(r'(?m)^([A-Za-z_][A-Za-z0-9_]*)\s*=(.*?)(?=^[A-Za-z_][A-Za-z0-9_]*\s*=|\Z)',
                         sauber, flags=re.S):
        for r in re.finditer(r'[A-Za-z_][A-Za-z0-9_]*', m.group(2)):
            if r.group(0) not in ('EOF',):
                refs.setdefault(r.group(0), []).append(zeile(m.start() + len(m.group(1)) + 1 + r.start()))

for n, zs in sorted(defs.items()):
    if len(zs) > 1:
        befunde.append("DOPPELT %s: Zeilen %s" % (n, ', '.join(map(str, zs))))
for n, zs in sorted(refs.items()):
    if n not in defs:
        befunde.append("UNDEFINIERT %s: referenziert in Zeile %s" % (n, zs[0]))
for n, zs in sorted(defs.items()):
    if n not in refs and n not in AUSNAHMEN:
        befunde.append("NICHT EINGEHAENGT %s: definiert in Zeile %d, von keiner Regel referenziert" % (n, zs[0]))

if '--namen' in sys.argv:
    # je Regel: Name<TAB>Hash des Regeltexts (ohne Kommentare/Leerraum)
    import hashlib
    def h(s): return hashlib.sha256(' '.join(s.split()).encode()).hexdigest()[:8]
    regeln = {}
    for start, blk in bloecke:
        roh = re.sub(r'\(\*.*?\*\)', ' ', '\n'.join(l for _, l in blk), flags=re.S)
        for m in re.finditer(r'(?m)^([A-Za-z_][A-Za-z0-9_]*)\s*=.*?(?=^[A-Za-z_][A-Za-z0-9_]*\s*=|\Z)', roh, flags=re.S):
            regeln[m.group(1)] = h(m.group(0))
    for n in sorted(defs):
        print('%s\t%s' % (n, regeln.get(n, '?')))
    # die Verhaltenstabellen 20.1 und 20.3 sind Regeln ohne Nichtterminal
    abschnitt = None
    for l in src:
        m = re.match(r'#+ (20\.\d)', l)
        if m: abschnitt = m.group(1)
        elif l.startswith('#'): abschnitt = None
        if abschnitt in ('20.1', '20.3') and l.startswith('| ') and not re.match(r'\| (Konstrukt|Fall) \|', l):
            print('%s/%s\t%s' % (abschnitt, l.split(' | ')[0][2:].strip(), h(l)))
    if any(l.startswith('## 20.0 ') for l in src):
        a = next(i for i, l in enumerate(src) if l.startswith('## 20.0 '))
        b = next(i for i in range(a + 1, len(src)) if src[i].startswith('## '))
        print('20.0/Rueckgabepfad\t%s' % h(' '.join(src[a:b])))
else:
    print("REGELN %d" % len(defs))
    for b in befunde:
        print(b)
