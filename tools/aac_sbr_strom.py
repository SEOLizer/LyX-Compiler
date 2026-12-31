#!/usr/bin/env python3
"""Haengt an jeden Rahmen eines AAC-LC-ADTS-Stroms ein Fuellelement mit
SBR-Nutzlast (#4177), so dass alle Zweige vorkommen: vier Gitterklassen,
Zeit- und Frequenzdeltas, Kopplung an/aus, beide Aufloesungen, Sinusoide,
Inversfilter-Modi, Kopfwechsel mitten im Strom, Glaettung, Limiter.

Aufruf: python3 -I tools/aac_sbr_strom.py <std/codec/aac_sbr_tables.lyx> <kern.aac> <ziel> <kanaele> [ps | zufallssaat]

Mit "ps" (nur Mono) traegt jeder Rahmen ps_data (#4178): IID grob/fein und
ICC in 10, 20 und 34 Baendern, Mischung Ra und Rb, Aufloesungswechsel, feste
und freie Huellkurvengrenzen, 0 bis 4 Huellkurven. Ohne IPD/OPD, ein
SBR-Kopf fuer den ganzen Strom.

Der Kern stammt vom FFmpeg-Encoder (22050 Hz). Ob richtig dekodiert wird,
entscheidet FFmpeg (tests/aac_sbr_4177_test.sh), nicht dieses Skript. Die
Bandzahlen rechnet es selbst, unabhaengig vom Dekoder.
"""
import math, random, re, sys

quelle = open(sys.argv[1], encoding='utf-8').read()
def feld(n):
    return [int(v, 0) for v in re.search(r'con %s: \[\d+\]int64 := \[(.*?)\];' % n, quelle, re.S).group(1).split(',')]
huff, hstart, versatz = feld('_sbrHuff'), feld('_sbrHuffStart'), feld('_sbrOffset')
KAN = int(sys.argv[4])
PS = sys.argv[5:] == ['ps']
assert not PS or KAN == 1
r = random.Random(4178 if PS else int(sys.argv[5]) if sys.argv[5:] else 4177 + KAN)
FS = 44100

class Bits:
    def __init__(s): s.b = []
    def put(s, wert, n): s.b += [(wert >> (n - 1 - i)) & 1 for i in range(n)]
    def huff(s, buch, delta):
        lav = (hstart[buch + 1] - hstart[buch] - 1) // 2
        e = huff[hstart[buch] + delta + lav]; s.put(e & 0xffffff, e >> 24)

def nint(x): return int(math.floor(x + 0.5))

def stufen(a, b, n):
    return [nint(a * (b / a) ** ((i + 1) / n)) - nint(a * (b / a) ** (i / n)) for i in range(n)]

def baender(h):
    """f_high, f_low, n_q nach ISO/IEC 14496-3, 4.6.18.3.2 (fuer 44100 Hz)."""
    k0 = nint(4000 * 128 / FS) + versatz[4 * 16 + h['start']]
    mini = nint(8000 * 128 / FS)
    if h['stop'] == 14: k2 = 2 * k0
    elif h['stop'] == 15: k2 = 3 * k0
    else: k2 = mini + sum(sorted(stufen(mini, 64, 13))[:h['stop']])
    k2 = min(k2, 64)
    if h['scale'] == 0:
        dk = 1 + h['alter']
        n = 2 * ((k2 - k0) // 2) if dk == 1 else 2 * nint((k2 - k0) / 4)
        w = [dk] * n
        rest, i = k2 - (k0 + n * dk), 0
        while rest < 0: w[i] -= 1; i += 1; rest += 1
        i = n - 1
        while rest > 0: w[i] += 1; i -= 1; rest -= 1
    else:
        je = 14 - 2 * h['scale']
        k1 = 2 * k0 if k2 / k0 > 2.2449 else k2
        def zahl(a, b, warp): return 2 * nint(je * math.log(b / a) / (2 * math.log(2) * warp))
        w = sorted(stufen(k0, k1, zahl(k0, k1, 1.0)))
        if k1 != k2:
            o = sorted(stufen(k1, k2, zahl(k1, k2, 1.3 if h['alter'] else 1.0)))
            if o[0] < w[-1]:
                aend = min(w[-1] - o[0], (o[-1] - o[0]) // 2)
                o[0] += aend; o[-1] -= aend
            w += sorted(o)
    m = [k0]
    for d in w: assert d > 0; m.append(m[-1] + d)
    hoch = m[h['xover']:]
    nh = len(hoch) - 1
    tief = [hoch[0]] + [hoch[2 * i - (nh & 1)] for i in range(1, nh // 2 + (nh & 1) + 1)]
    nq = max(1, nint(h['noise'] * math.log2(tief[-1] / hoch[0]))) if h['noise'] else 1
    assert hoch[0] <= 32 and hoch[-1] - hoch[0] <= 35 and nq <= 5
    return hoch, tief, nq

KOEPFE = [
    dict(amp=1, start=5, stop=9, xover=0, scale=2, alter=1, noise=2, limb=2, limg=2, interpol=1, glatt=1),
    dict(amp=0, start=11, stop=9, xover=1, scale=1, alter=0, noise=3, limb=1, limg=1, interpol=0, glatt=0),
    dict(amp=1, start=7, stop=10, xover=0, scale=0, alter=0, noise=1, limb=3, limg=3, interpol=1, glatt=0),
    dict(amp=0, start=3, stop=6, xover=2, scale=3, alter=1, noise=0, limb=0, limg=0, interpol=0, glatt=1),
]

# PS-Strom: k0 = 8 bei 35 Baendern darueber, das braucht sechs HF-Patches, von
# denen der letzte entfaellt (so auch die Testdateien von Coding Technologies).
KOPF_PS = dict(amp=1, start=0, stop=8, xover=0, scale=0, alter=0, noise=2, limb=2, limg=2, interpol=1, glatt=1)

def kopf(o, h):
    o.put(h['amp'], 1); o.put(h['start'], 4); o.put(h['stop'], 4); o.put(h['xover'], 3); o.put(0, 2)
    o.put(1, 1); o.put(1, 1)
    o.put(h['scale'], 2); o.put(h['alter'], 1); o.put(h['noise'], 2)
    o.put(h['limb'], 2); o.put(h['limg'], 2); o.put(h['interpol'], 1); o.put(h['glatt'], 1)

def gitter(vorn):
    """vorn: Ueberhang des vorigen Rahmens in Zeitschlitzen (0..3)."""
    while True:
        kl = r.randrange(4) if vorn == 0 else r.choice((2, 3))
        g = dict(kl=kl, var0=vorn, var1=0, rel0=[], rel1=[], zeiger=0)
        if kl == 0:
            g['ne'] = r.choice((1, 2, 4)); g['fr'] = [r.randrange(2)] * g['ne']
            te = [0, 16] if g['ne'] == 1 else [i * (16 // g['ne']) for i in range(g['ne'] + 1)]
        else:
            if kl in (1, 3): g['var1'] = r.randrange(4)
            n0 = r.randrange(4) if kl in (2, 3) else 0
            n1 = r.randrange(4) if kl in (1, 3) else 0
            ne = n0 + n1 + 1
            if ne > 5: continue
            g['ne'] = ne
            g['rel0'] = [r.randrange(4) for _ in range(n0)]
            g['rel1'] = [r.randrange(4) for _ in range(n1)]
            a, b = vorn, 16 + g['var1']
            te = [a]
            for d in g['rel0']: te.append(te[-1] + 2 * d + 2)
            hinten = [b]
            for d in g['rel1']: hinten.append(hinten[-1] - (2 * d + 2))
            te += hinten[::-1]
            g['zeiger'] = r.randrange(ne + 1)
            g['fr'] = [r.randrange(2) for _ in range(ne)]
        if len(te) != g['ne'] + 1 or any(y <= x for x, y in zip(te, te[1:])): continue
        ne, p = g['ne'], g['zeiger']
        if ne > 1:
            if kl == 0: mitte = ne // 2
            elif kl == 2: mitte = 1 if p == 0 else ne - 1 if p == 1 else p - 1
            else: mitte = ne - 1 if p <= 1 else ne + 1 - p
            if not 0 < mitte < ne: continue
        return g

def gitter_bits(o, g):
    kl, ne = g['kl'], g['ne']
    o.put(kl, 2)
    if kl == 0:
        o.put(ne.bit_length() - 1, 2); o.put(g['fr'][0], 1)
        return
    if kl in (2, 3): o.put(g['var0'], 2)
    if kl in (1, 3): o.put(g['var1'], 2)
    if kl in (2, 3): o.put(len(g['rel0']), 2)
    if kl in (1, 3): o.put(len(g['rel1']), 2)
    for d in g['rel0'] + g['rel1']: o.put(d, 2)
    o.put(g['zeiger'], ne.bit_length())
    for v in (g['fr'][::-1] if kl == 1 else g['fr']): o.put(v, 1)

def huellen(o, k, g, df, amp, balance, hoch, tief):
    """Waehlt die Werte so, dass sie im sinnvollen Bereich bleiben. Gemerkt
    wird der Wert, wie der Dekoder ihn rechnet (Balance: doppelt)."""
    lo, hi = (10, 34) if amp == 0 else (5, 17)
    if balance: lo, hi = (7, 17) if amp == 0 else (3, 9)
    s = 2 if balance else 1
    buch = (2 if balance else 0) + (4 if amp else 0)
    for l in range(g['ne']):
        t = hoch if g['fr'][l] else tief
        alt_t, alt = k.get('t'), k.get('e')
        if df[l] and alt is None: df[l] = 0
        neu = []
        for b in range(len(t) - 1):
            ziel = r.randrange(lo, hi)
            if df[l]:
                if len(alt_t) == len(t): vor = alt[b]
                elif g['fr'][l]: vor = alt[max(i for i in range(len(alt_t) - 1) if alt_t[i] <= t[b])]
                else: vor = alt[alt_t.index(t[b])]
                d = max(-2, min(2, ziel - vor // s))
                o.huff(buch, d); neu.append(vor + s * d)
            elif b == 0:
                o.put(ziel, (6 if balance else 7) - amp); neu.append(s * ziel)
            else:
                d = max(-3, min(3, ziel - neu[-1] // s))
                o.huff(buch + 1, d); neu.append(neu[-1] + s * d)
        assert all(0 <= v <= 127 for v in neu)
        k['e'], k['t'] = neu, t

def rauschen(o, k, g, df, balance, nq):
    lo, hi = (3, 9) if balance else (4, 16)
    s = 2 if balance else 1
    for l in range(1 if g['ne'] == 1 else 2):
        alt = k.get('q')
        if df[l] and alt is None: df[l] = 0
        neu = []
        for b in range(nq):
            ziel = r.randrange(lo, hi)
            if df[l]:
                d = max(-2, min(2, ziel - alt[b] // s))
                o.huff(9 if balance else 8, d); neu.append(alt[b] + s * d)
            elif b == 0:
                o.put(ziel, 5); neu.append(s * ziel)
            else:
                d = max(-3, min(3, ziel - neu[-1] // s))
                o.huff(7 if balance else 5, d); neu.append(neu[-1] + s * d)
        assert all(0 <= v <= 30 for v in neu)
        k['q'] = neu

def sinus(o, hoch):
    an = r.random() < 0.3
    o.put(an, 1)
    if an:
        for _ in range(len(hoch) - 1): o.put(r.random() < 0.25, 1)

ps = dict(iid=[0] * 34, icc=[0] * 34)

def ps_data(o, nr):
    """Kopf alle 4 Rahmen, neue Betriebsart alle 8 (mit Kopf). Im ersten
    Rahmen einer Betriebsart keine Zeitdeltas: ueber zwei Aufloesungen hinweg
    ist offen, welches Band Vorgaenger ist."""
    if nr % 8 == 0:
        ps['eiid'], ps['eicc'] = int(r.random() < 0.9), int(r.random() < 0.9)
        # zuerst jede Aufloesung mit jeder Quantisierung, dann Zufall
        fest = [(1, 1), (2, 5), (0, 0), (5, 2), (4, 4), (3, 3), (1, 4), (2, 2)]
        ps['miid'], ps['micc'] = fest[nr // 8] if nr // 8 < len(fest) else (r.randrange(6), r.randrange(6))
        ps['ext'] = r.randrange(2)
    kopf_da = nr % 4 == 0
    o.put(kopf_da, 1)
    if kopf_da:
        o.put(ps['eiid'], 1)
        if ps['eiid']: o.put(ps['miid'], 3)
        o.put(ps['eicc'], 1)
        if ps['eicc']: o.put(ps['micc'], 3)
        o.put(ps['ext'], 1)
    klasse = r.randrange(2)
    breit = (ps['eiid'] and ps['miid'] % 3 == 2) or (ps['eicc'] and ps['micc'] % 3 == 2)
    idx = r.randrange(3 - klasse if breit else 4)  # Fuellelement: hoechstens 269 Byte
    if nr % 8 == 0 and klasse == 0 and idx == 0: idx = 1
    n = [[0, 1, 2, 4], [1, 2, 3, 4]][klasse][idx]
    o.put(klasse, 1); o.put(idx, 2)
    if klasse:
        for g in sorted(r.sample(range(32), n)): o.put(g, 5)
    fein = ps['miid'] >= 3
    for name, an, mode, buch, lo, hi in (
            ('iid', ps['eiid'], ps['miid'], 12 if fein else 10, -15 if fein else -7, 15 if fein else 7),
            ('icc', ps['eicc'], ps['micc'], 14, 0, 7)):
        anzahl = (10, 20, 34)[mode % 3]
        if not an:
            ps[name] = [0] * 34
            continue
        for e in range(n):
            dt = 0 if nr % 8 == 0 and e == 0 else r.randrange(2)
            o.put(dt, 1)
            neu = [0] * 34
            for b in range(anzahl):
                ziel = r.randrange(lo, hi + 1)
                vor = ps[name][b] if dt else (neu[b - 1] if b else 0)
                o.huff(buch + dt, ziel - vor)
                neu[b] = ziel
            ps[name] = neu
    if ps['ext']:                                  # reservierte PS-Erweiterung
        o.put(1, 4); o.put(3, 2); o.put(0x2a, 6)

def dtdf(g):
    return [r.randrange(2) for _ in range(g['ne'])], [r.randrange(2) for _ in range(2)]

kanaele = [{}, {}]
ueberhang = [0, 0]

def nutzlast(nr):
    o = Bits()
    mit_kopf = nr % 4 == 0
    h = KOPF_PS if PS else KOEPFE[(nr // 12) % len(KOEPFE)]
    if nr % 12 == 0:
        for k in kanaele: k.clear()
    o.put(mit_kopf, 1)
    if mit_kopf: kopf(o, h)
    hoch, tief, nq = baender(h)
    o.put(0, 1)                                    # bs_data_extra
    # gekoppelt teilen beide Kanaele ein Gitter: nur bei gleichem Ueberhang
    kopplung = KAN == 2 and r.random() < 0.5 and ueberhang[0] == ueberhang[1]
    if KAN == 2: o.put(kopplung, 1)
    gs = [gitter(ueberhang[0])]
    if KAN == 2:
        if kopplung: gs.append(gs[0])
        else: gs.append(gitter(ueberhang[1]))
    for i, g in enumerate(gs): ueberhang[i] = g['var1'] if g['kl'] in (1, 3) else 0
    gitter_bits(o, gs[0])
    if KAN == 2 and not kopplung: gitter_bits(o, gs[1])
    amp = [0 if (g['kl'] == 0 and g['ne'] == 1) else h['amp'] for g in gs]
    dfs = [dtdf(g) for g in gs]
    for k, g, (de, dq) in zip(kanaele, gs, dfs):   # ohne Vorgeschichte nur df
        if 'e' not in k: de[0] = 0
        if 'q' not in k: dq[0] = 0
    for g, (de, dq) in zip(gs, dfs):
        for v in de: o.put(v, 1)
        for v in dq[:1 if g['ne'] == 1 else 2]: o.put(v, 1)
    for _ in range(1 if kopplung else KAN):
        for _ in range(nq): o.put(r.randrange(4), 2)
    def env(i): huellen(o, kanaele[i], gs[i], dfs[i][0], amp[i], kopplung and i == 1, hoch, tief)
    def rau(i): rauschen(o, kanaele[i], gs[i], dfs[i][1], kopplung and i == 1, nq)
    if KAN == 1: env(0); rau(0)
    elif kopplung: env(0); rau(0); env(1); rau(1)
    else: env(0); env(1); rau(0); rau(1)
    for _ in range(KAN): sinus(o, hoch)
    if PS:                                         # EXTENSION_ID_PS
        d = Bits(); d.put(2, 2); ps_data(d, nr)
        d.b += [0] * (-len(d.b) % 8)
        n = len(d.b) // 8
        o.put(1, 1)
        if n < 15: o.put(n, 4)
        else: o.put(15, 4); o.put(n - 15, 8)
        o.b += d.b
    elif nr % 5 == 0:                   # reservierte SBR-Erweiterung
        o.put(1, 1); o.put(2, 4); o.put(1, 2); o.put(0x2aaa, 14)
    else: o.put(0, 1)
    return o.b

def bits_von(b): return [(x >> (7 - i)) & 1 for x in b for i in range(8)]

kern = open(sys.argv[2], 'rb').read()
aus, pos, nr = b'', 0, 0
while pos + 7 <= len(kern):
    laenge = ((kern[pos + 3] & 3) << 11) | (kern[pos + 4] << 3) | (kern[pos + 5] >> 5)
    block = bits_von(kern[pos + 7:pos + laenge])
    ende = max(i for i, v in enumerate(block) if v)
    assert block[ende - 2:ende + 1] == [1, 1, 1], 'END fehlt'
    last = [1, 1, 0, 1] + nutzlast(nr)             # extension_type 13
    last += [0] * (-len(last) % 8)
    zahl = len(last) // 8
    f = Bits()
    f.put(6, 3)
    if zahl < 15: f.put(zahl, 4)
    else: assert zahl < 270; f.put(15, 4); f.put(zahl - 14, 8)
    nutz = block[:ende - 2] + f.b + last + [1, 1, 1]
    nutz += [0] * (-len(nutz) % 8)
    daten = bytes(int(''.join(map(str, nutz[i:i + 8])), 2) for i in range(0, len(nutz), 8))
    n = len(daten) + 7
    assert n < 8192
    kopfb = bytearray(kern[pos:pos + 7])
    kopfb[3] = (kopfb[3] & 0xfc) | (n >> 11); kopfb[4] = (n >> 3) & 255; kopfb[5] = ((n & 7) << 5) | (kopfb[5] & 31)
    aus += bytes(kopfb) + daten
    pos += laenge
    nr += 1
open(sys.argv[3], 'wb').write(aus)
