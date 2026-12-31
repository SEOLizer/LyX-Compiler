#!/usr/bin/env python3
"""Erzeugt std/codec/aac_tables.lyx (#4176) aus zwei fremden Umsetzungen.

Aufruf: python3 -I tools/aac_tabellen_erzeugen.py <libxaac> <oxideav-aac> [ziel]

Jede Tabelle wird aus BEIDEN Quellen gelesen und Eintrag fuer Eintrag
verglichen; eine Abweichung bricht ab, bevor etwas geschrieben wird.
Herkunft, Staende und Lizenzen: std/codec/aac_tables.LICENSE.
Die Quellen werden nur als Text gelesen, nichts davon wird ausgefuehrt.
"""
import re, sys
from fractions import Fraction
from pathlib import Path

X, O = Path(sys.argv[1]), Path(sys.argv[2])
ZIEL = Path(sys.argv[3] if len(sys.argv) > 3 else 'std/codec/aac_tables.lyx')

def lies(p):
    return p.read_text(encoding='utf-8', errors='replace')

def ohne_kommentare(s):
    return re.sub(r'//[^\n]*', '', re.sub(r'/\*.*?\*/', '', s, flags=re.S))

def block(s, ab, auf, zu):
    """Inhalt der ersten ausgeglichenen Klammer ab Position ab."""
    i = s.index(auf, ab)
    tiefe = 0
    for j in range(i, len(s)):
        tiefe += (s[j] == auf) - (s[j] == zu)
        if tiefe == 0:
            return s[i + 1:j]
    raise ValueError('Klammer offen')

def zahlen(s):
    return [int(z.replace('_', ''), 0) for z in re.findall(r'-?0x[0-9a-fA-F_]+|-?\b\d[\d_]*', ohne_kommentare(s))]

def gleich(name, a, b):
    if a != b:
        n = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        sys.exit('ABWEICHUNG %s: Laengen %d/%d, erstmals bei %d' % (name, len(a), len(b), n))
    print('gleich %-22s %d Eintraege' % (name, len(a)))
    return a

# ── Huffman ────────────────────────────────────────────────────────────────
xrom = lies(X / 'encoder/ixheaace_rom.c')
xtab = xrom[xrom.index('const ixheaace_huffman_tables ixheaace_enc_huff_tab'):]

def xaac(marke):
    return zahlen(block(xtab, xtab.index('/*%s*/' % marke), '{', '}'))

def paare(datei, name):
    s = lies(O / 'src' / datei)
    s = s[s.index('const %s:' % name):]
    s = ohne_kommentare(block(s, s.index('='), '[', ']'))
    return [(int(l), int(c.replace('_', ''), 0))
            for l, c in re.findall(r'\(\s*(\d+)\s*,\s*(0x[0-9a-fA-F_]+|\d+)\s*\)', s)]

def pruefe_code(name, buch):
    worte = sorted(format(c, '0%db' % l) for l, c in buch)
    if any(b.startswith(a) for a, b in zip(worte, worte[1:])):
        sys.exit('NICHT praefixfrei: ' + name)
    if sum(Fraction(1, 2 ** l) for l, _ in buch) != 1:
        sys.exit('Kraft-Summe != 1: ' + name)

groessen = [81, 81, 81, 81, 81, 81, 64, 64, 169, 169, 289]
laengen = {}
for marke, a, b in (('huff_ltab1_2', 1, 2), ('huff_ltab3_4', 3, 4), ('huff_ltab5_6', 5, 6),
                    ('huff_ltab7_8', 7, 8), ('huff_ltab9_10', 9, 10)):
    w = xaac(marke)
    laengen[a] = [v >> 8 for v in w]
    laengen[b] = [v & 255 for v in w]
laengen[11] = xaac('huff_ltab11')

buecher = []
paar = list(zip(xaac('huff_ltabscf'), xaac('huff_ctabscf')))
buecher.append(gleich('Huffman Skalenfaktor', paar, paare('scale_factor_data.rs', 'HCOD_SF')))
pruefe_code('SF', buecher[0])
for n in range(1, 12):
    paar = list(zip(laengen[n], xaac('huff_ctab%d' % n)))
    if len(paar) != groessen[n - 1]:
        sys.exit('Buch %d: %d statt %d' % (n, len(paar), groessen[n - 1]))
    buecher.append(gleich('Huffman Buch %d' % n, paar, paare('spectrum_huffman.rs', 'HCOD%d' % n)))
    pruefe_code(str(n), buecher[n])

# ── Skalenfaktorbaender ────────────────────────────────────────────────────
xsfb = lies(X / 'decoder/ixheaacd_rom.c')
osfb = lies(O / 'src/swb_offset.rs')

def x_off(name):
    s = xsfb[xsfb.index('ixheaacd_sfb_%s[]' % name):]
    return [0] + [v for v in zahlen(block(s, 0, '{', '}')) if v > 0]

def o_off(name):
    s = osfb[osfb.index('const %s:' % name):]
    return zahlen(block(s, s.index('='), '[', ']'))

# Familie: (samplingFrequencyIndex, libxaac lang, libxaac kurz, oxideav lang, kurz)
familien = [
    ((0, 1),      '96_1024', '96_128', 'SWB_OFFSET_LONG_88200_96000', 'SWB_OFFSET_SHORT_88200_96000'),
    ((2,),        '64_1024', '64_128', 'SWB_OFFSET_LONG_64000', 'SWB_OFFSET_SHORT_64000'),
    ((3, 4),      '48_1024', '48_128', 'SWB_OFFSET_LONG_44100_48000', 'SWB_OFFSET_SHORT_32000_44100_48000'),
    ((5,),        '32_1024', '48_128', 'SWB_OFFSET_LONG_32000', 'SWB_OFFSET_SHORT_32000_44100_48000'),
    ((6, 7),      '24_1024', '24_128', 'SWB_OFFSET_LONG_22050_24000', 'SWB_OFFSET_SHORT_22050_24000'),
    ((8, 9, 10),  '16_1024', '16_128', 'SWB_OFFSET_LONG_11025_12000_16000', 'SWB_OFFSET_SHORT_11025_12000_16000'),
    ((11,),       '8_1024',  '8_128',  'SWB_OFFSET_LONG_8000', 'SWB_OFFSET_SHORT_8000'),
]
sfb = [[None] * 12, [None] * 12]
for fs, xl, xk, ol, ok in familien:
    for art, xn, on, ende in ((0, xl, ol, 1024), (1, xk, ok, 128)):
        t = gleich('sfb %s' % xn, x_off(xn), o_off(on))
        if t[-1] != ende or any(a >= b for a, b in zip(t, t[1:])):
            sys.exit('sfb %s unplausibel' % xn)
        for i in fs:
            sfb[art][i] = t

# ── TNS-Bandgrenzen, Abtastraten ───────────────────────────────────────────
xa = lies(X / 'decoder/ixheaacd_aac_rom.c')
xa = xa[xa.index('tns_max_bands_tbl[12][2]'):]
xt = zahlen(block(xa, xa.index('\n'), '{', '}'))
otns = lies(O / 'src/tns_max.rs')

def o_tns(name):
    s = otns[otns.index('const %s:' % name):]
    return zahlen(block(s, s.index('='), '[', ']'))

tns_lang = gleich('TNS_MAX_BANDS lang', xt[0::2], o_tns('TNS_MAX_BANDS_LONG_NON_PQF'))
tns_kurz = gleich('TNS_MAX_BANDS kurz', xt[1::2], o_tns('TNS_MAX_BANDS_SHORT_NON_PQF'))

xr = lies(X / 'encoder/ixheaace_common_rom.c')
xr = xr[xr.index('ia_sampl_freq_table[16]'):]
ors = lies(O / 'src/adts.rs')
ors = ors[ors.index('const ADTS_SAMPLE_RATES_HZ'):]
raten = gleich('Abtastraten', zahlen(block(xr, xr.index('='), '{', '}'))[:13],
               zahlen(block(ors, ors.index('='), '[', ']'))[:13])

# ── Ausgabe ────────────────────────────────────────────────────────────────
def feld(name, werte, hexa=False):
    f = (lambda v: '0x%x' % v) if hexa else str
    zeilen = ['    ' + ', '.join(f(v) for v in werte[i:i + 10]) for i in range(0, len(werte), 10)]
    return 'con %s: [%d]int64 := [\n%s\n];\n' % (name, len(werte), ',\n'.join(zeilen))

def reihen(tabellen):
    start, flach = [], []
    for t in tabellen:
        if t not in [x for x, _ in start]:
            start.append((t, len(flach)))
            flach += t
    wo = [next(p for x, p in start if x == t) for t in tabellen]
    return wo, flach

huff_start, huff = [], []
for b in buecher:
    huff_start.append(len(huff))
    huff += [(l << 24) | c for l, c in b]
huff_start.append(len(huff))
lo, lf = reihen(sfb[0])
ko, kf = reihen(sfb[1])

aus = ['''// std/codec/aac_tables.lyx — Tabellen des AAC-Dekoders (#4176).
// Maschinell erzeugt von tools/aac_tabellen_erzeugen.py, nicht von Hand aendern.
// Herkunft und Lizenz: std/codec/aac_tables.LICENSE.

unit std.codec.aac_tables;
''',
    feld('_aacHuffStart', huff_start), feld('_aacHuff', huff, True),
    feld('_aacSfbLangAb', lo), feld('_aacSfbLangZahl', [len(t) - 1 for t in sfb[0]]), feld('_aacSfbLang', lf),
    feld('_aacSfbKurzAb', ko), feld('_aacSfbKurzZahl', [len(t) - 1 for t in sfb[1]]), feld('_aacSfbKurz', kf),
    feld('_aacTnsLang', tns_lang), feld('_aacTnsKurz', tns_kurz), feld('_aacRaten', raten),
    '''// Buch 0 = Skalenfaktoren, 1..11 = Spektralbuecher.
pub fn AacHuffCount(book: int64): int64 { return _aacHuffStart[book + 1] - _aacHuffStart[book]; }
// (length << 24) | codeword
pub fn AacHuffEntry(book: int64, idx: int64): int64 { return _aacHuff[_aacHuffStart[book] + idx]; }
// fs: samplingFrequencyIndex 0..11
pub fn AacSwbCount(fs: int64, short: bool): int64 {
  if (short) { return _aacSfbKurzZahl[fs]; }
  return _aacSfbLangZahl[fs];
}
pub fn AacSwbOffset(fs: int64, short: bool, sfb: int64): int64 {
  if (short) { return _aacSfbKurz[_aacSfbKurzAb[fs] + sfb]; }
  return _aacSfbLang[_aacSfbLangAb[fs] + sfb];
}
pub fn AacTnsMaxBands(fs: int64, short: bool): int64 {
  if (short) { return _aacTnsKurz[fs]; }
  return _aacTnsLang[fs];
}
// index 0..12
pub fn AacSampleRate(idx: int64): int64 { return _aacRaten[idx]; }
''']
ZIEL.write_text('\n'.join(aus), encoding='utf-8')
print('geschrieben', ZIEL, len(huff), 'Huffman-Eintraege')
