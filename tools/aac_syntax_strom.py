#!/usr/bin/env python3
"""Baut ADTS-Stroeme, die Zweige treffen, die der FFmpeg-Encoder nicht erzeugt
(#4176): pulse_data, Fensterformen, Gruppierung, TNS in beiden Richtungen,
getrennte Fenster, Intensity mit Vorzeichen, Escapes, Datenelement.

Aufruf: python3 -I tools/aac_syntax_strom.py <std/codec/aac_tables.lyx> <ziel> <kanaele>

Die Huffman-Worte kommen aus aac_tables.lyx. Ob der Strom richtig dekodiert
wird, entscheidet FFmpeg (tests/aac_lc_4176_test.sh), nicht dieses Skript.
"""
import random, re, sys

quelle = open(sys.argv[1], encoding='utf-8').read()
def feld(n):
    return [int(v, 0) for v in re.search(r'con %s: \[\d+\]int64 := \[(.*?)\];' % n, quelle, re.S).group(1).split(',')]
huff, start = feld('_aacHuff'), feld('_aacHuffStart')
sfbl, sfbk = feld('_aacSfbLang'), feld('_aacSfbKurz')
ab_l, ab_k, n_l, n_k = (feld(n) for n in ('_aacSfbLangAb', '_aacSfbKurzAb', '_aacSfbLangZahl', '_aacSfbKurzZahl'))

FS, KAN = 4, int(sys.argv[3])          # 44100 Hz
r = random.Random(4176 + KAN)

class Bits:
    def __init__(s): s.b = []
    def put(s, wert, n): s.b += [(wert >> (n - 1 - i)) & 1 for i in range(n)]
    def huff(s, buch, i):
        e = huff[start[buch] + i]; s.put(e & 0xffffff, e >> 24)
    def bytes(s):
        b = s.b + [0] * (-len(s.b) % 8)
        return bytes(int(''.join(map(str, b[i:i + 8])), 2) for i in range(0, len(b), 8))

def tupel(o, buch):
    dim, radix, off = (4, 3, 1) if buch <= 2 else (4, 3, 0) if buch <= 4 else (2, 9, 4) if buch <= 6 else \
                      (2, 8, 0) if buch <= 8 else (2, 13, 0) if buch <= 10 else (2, 17, 0)
    # meist kleine Werte, sonst uebersteuert das Ergebnis und verdeckt Fehler
    werte = [0 if r.random() < 0.6 else r.randrange(radix) - off for _ in range(dim)]
    if off and buch <= 6:
        werte = [v if r.random() < 0.4 else 0 for v in werte]
    i = 0
    for v in werte: i = i * radix + v + off
    o.huff(buch, i)
    if off: return
    for v in werte:
        if v: o.put(r.randrange(2), 1)
    if buch == 11:
        for v in werte:
            if v == 16:
                betrag = r.choice((16, 17, 31, 32, 100, 700))
                n = betrag.bit_length() - 1
                o.put((1 << (n - 4)) - 1, n - 4); o.put(0, 1); o.put(betrag - (1 << n), n)

def ics_info(o, k):
    o.put(0, 1); o.put(k['seq'], 2); o.put(k['form'], 1)
    if k['seq'] == 2: o.put(k['max'], 4); o.put(k['gruppen'], 7)
    else: o.put(k['max'], 6); o.put(0, 1)

def laengen(k):
    if k['seq'] != 2: return [1]
    g = [1]
    for i in range(6, -1, -1):
        if (k['gruppen'] >> i) & 1: g[-1] += 1
        else: g.append(1)
    return g

def kanal(o, k, mit_info, rechts, rauschen):
    kurz = k['seq'] == 2
    sf0 = r.randrange(118, 140)
    o.put(sf0, 8)
    if mit_info: ics_info(o, k)
    cbs, bits, esc = [], 3 if kurz else 5, 7 if kurz else 31
    for _ in laengen(k):
        g, i = [], 0
        while i < k['max']:
            wahl = [0] + list(range(1, 12)) * 2 + ([13] if rauschen else []) + ([14, 15] * 3 if rechts else [])
            cb, l = r.choice(wahl), min(r.choice((1, 2, 3, 9, 40)), k['max'] - i)
            o.put(cb, 4)
            rest = l
            while rest >= esc: o.put(esc, bits); rest -= esc
            o.put(rest, bits)
            g += [cb] * l; i += l
        cbs.append(g)
    sf, erst = sf0, True
    for g in cbs:
        for cb in g:
            if cb == 0: continue
            if cb >= 14: o.huff(0, 60 + r.randrange(-2, 3))
            elif cb == 13:
                if erst: o.put(256 + 0, 9); erst = False
                else: o.huff(0, 60 + r.randrange(-2, 3))
            else:
                d = r.randrange(-3, 4)
                d = max(108 - sf, min(140 - sf, d)); sf += d
                o.huff(0, 60 + d)
    # pulse_data nur in kodierten Baendern: woanders gibt es keinen
    # Skalenfaktor, und kein Encoder setzt dort einen Puls
    pulse = None
    if not kurz and r.random() < 0.8:
        kodiert = [(sfbl[ab_l[FS] + i], sfbl[ab_l[FS] + i + 1]) for i, cb in enumerate(cbs[0]) if 1 <= cb <= 11]
        start_sfb = r.randrange(0, min(30, n_l[FS]))
        pos, pulse = sfbl[ab_l[FS] + start_sfb], []
        for _ in range(r.randrange(1, 5)):
            frei = [d for d in range(32) if any(u <= pos + d < e for u, e in kodiert)]
            if not frei: break
            d = r.choice(frei); pos += d; pulse.append((d, r.randrange(16)))
    if pulse:
        o.put(1, 1); o.put(len(pulse) - 1, 2); o.put(start_sfb, 6)
        for d, amp in pulse: o.put(d, 5); o.put(amp, 4)
    else: o.put(0, 1)
    if r.random() < 0.7:                       # tns_data
        o.put(1, 1)
        for _ in range(8 if kurz else 1):
            nf = r.randrange(2) if kurz else r.randrange(4)
            o.put(nf, 1 if kurz else 2)
            if not nf: continue
            res = r.randrange(2); o.put(res, 1)
            for _ in range(nf):
                o.put(r.randrange(1, 16 if kurz else 30), 4 if kurz else 6)
                ordnung = r.randrange(0, 8 if kurz else 13)
                o.put(ordnung, 3 if kurz else 5)
                if ordnung:
                    o.put(r.randrange(2), 1); komp = r.randrange(2); o.put(komp, 1)
                    for i in range(ordnung):
                        breite = 3 + res - komp
                        # nur der erste Koeffizient darf gross sein (Stabilitaet)
                        o.put(r.choice((0, 1, (1 << breite) - 1)), breite)
    else: o.put(0, 1)
    o.put(0, 1)                                # gain_control
    tab, ab = (sfbk, ab_k) if kurz else (sfbl, ab_l)
    for g, l in zip(cbs, laengen(k)):
        for b, cb in enumerate(g):
            if 1 <= cb <= 11:
                breite = tab[ab[FS] + b + 1] - tab[ab[FS] + b]
                for _ in range(l * breite // (4 if cb <= 4 else 2)): tupel(o, cb)

def fenster(seq):
    k = {'seq': seq, 'form': r.randrange(2), 'gruppen': r.randrange(128)}
    grenze = n_k[FS] if seq == 2 else n_l[FS]
    k['max'] = r.choice((grenze, r.randrange(1, grenze + 1)))
    return k

aus = b''
folge = [0, 0, 1, 2, 2, 3, 0, 1, 3, 0] * 3
for nr, seq in enumerate(folge):
    o = Bits()
    if nr % 7 == 0:                            # data_stream_element
        o.put(4, 3); o.put(0, 4); o.put(1, 1); o.put(3, 8)
        o.b += [0] * (-len(o.b) % 8)
        o.put(0xabcdef, 24)
    if KAN == 1:
        o.put(0, 3); o.put(0, 4)
        kanal(o, fenster(seq), True, False, False)
    else:
        o.put(1, 3); o.put(0, 4)
        gemeinsam = r.randrange(3) > 0
        o.put(gemeinsam, 1)
        a = fenster(seq)
        if gemeinsam:
            ics_info(o, a)
            maske = r.randrange(3); o.put(maske, 2)
            if maske == 1:
                for _ in range(len(laengen(a)) * a['max']): o.put(r.randrange(2), 1)
            b = a
        else: b = fenster(seq)
        kanal(o, a, not gemeinsam, False, False)
        kanal(o, b, not gemeinsam, gemeinsam, False)
    o.put(7, 3)
    nutz = o.bytes()
    h = Bits()
    h.put(0xfff, 12); h.put(0, 1); h.put(0, 2); h.put(1, 1); h.put(1, 2); h.put(FS, 4); h.put(0, 1)
    h.put(KAN, 3); h.put(0, 4); h.put(len(nutz) + 7, 13); h.put(0x7ff, 11); h.put(0, 2)
    assert len(nutz) + 7 < 8192, 'Rahmen zu gross'
    aus += h.bytes() + nutz
open(sys.argv[2], 'wb').write(aus)
