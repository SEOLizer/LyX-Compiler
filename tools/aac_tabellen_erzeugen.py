#!/usr/bin/env python3
"""Erzeugt std/codec/aac_tables.lyx (#4176) aus zwei fremden Umsetzungen.

Aufruf: python3 -I tools/aac_tabellen_erzeugen.py <libxaac> <oxideav-aac> <aosp-base> [ziel] [sbr-ziel]

<aosp-base> ist platform/frameworks/base (android-4.0.4_r2.1, pvaac): zweite
Quelle fuer das Glaettungsfilter, das libxaac nur genaehert fuehrt.

Jede Tabelle wird aus BEIDEN Quellen gelesen und Eintrag fuer Eintrag
verglichen; eine Abweichung bricht ab, bevor etwas geschrieben wird.
Herkunft, Staende und Lizenzen: std/codec/aac_tables.LICENSE.
Die Quellen werden nur als Text gelesen, nichts davon wird ausgefuehrt.
"""
import re, sys
from fractions import Fraction
from pathlib import Path

X, O = Path(sys.argv[1]), Path(sys.argv[2])
P = Path(sys.argv[3]) / 'media/libstagefright/codecs/aacdec'
ZIEL = Path(sys.argv[4] if len(sys.argv) > 4 else 'std/codec/aac_tables.lyx')
SBRZIEL = Path(sys.argv[5] if len(sys.argv) > 5 else 'std/codec/aac_sbr_tables.lyx')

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
            for l, c in re.findall(r'\(\s*(\d+)\s*,\s*(0x[0-9a-fA-F_]+|0b[01_]+|\d+)\s*\)', s)]

def pruefe_code(name, buch, voll=True):
    worte = sorted(format(c, '0%db' % l) for l, c in buch)
    if any(b.startswith(a) for a, b in zip(worte, worte[1:])):
        sys.exit('NICHT praefixfrei: ' + name)
    summe = sum(Fraction(1, 2 ** l) for l, _ in buch)
    if summe > 1 or (voll and summe != 1):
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

# ── SBR und PS (#4177, #4178) ──────────────────────────────────────────────
import math

xsbr = lies(X / 'decoder/ixheaacd_sbr_rom.c')
esbr = lies(X / 'encoder/ixheaace_sbr_rom.c')

def x_tab(name):
    """Initialisierer hinter der Kommentarzeile '// TYP name[..]' (libxaac)."""
    m = re.search(r'//\s*(?:const\s+)?\w+\s+(?://\s*)?%s\b[^\n]*\n(?:\s*//[^\n]*\n)*' % name, xsbr)
    if not m:
        sys.exit('libxaac: Tabelle fehlt: ' + name)
    return ohne_kommentare(block(xsbr, m.end(), '{', '}'))

def o_tab(datei, name):
    s = lies(O / 'src' / datei)
    s = s[re.search(r'const %s:' % name, s).start():]
    return ohne_kommentare(block(s, s.index('='), '[', ']'))

def gleitzahlen(s):
    werte = []
    s = re.sub(r'(?<=[\d.])f\b', '', ohne_kommentare(s))
    for t in re.findall(r'-?\b\d+(?:\.\d+)?(?:[eE]-?\d+)?(?:\s*/\s*\d+\.\d+)?', s):
        a, _, b = t.partition('/')
        werte.append(float(a) / float(b) if b else float(a))
    return werte

def nahe(name, a, b, tol):
    if len(a) != len(b):
        sys.exit('ABWEICHUNG %s: Laengen %d/%d' % (name, len(a), len(b)))
    for i, (x, y) in enumerate(zip(a, b)):
        if abs(x - y) > tol:
            sys.exit('ABWEICHUNG %s bei %d: %r / %r' % (name, i, x, y))
    print('gleich %-22s %d Eintraege (<= %g)' % (name, len(a), tol))

# Huffman SBR: libxaac gepackt (Symbol<<5 | Laenge, Suche ueber fuehrende
# Einsen), nachgebaut wie ixheaacd_huffman_decode und je Codewort befragt.
def x_hcod(eingabe, index, wort32):
    maske = ((0x80000000 - (1 << (31 - eingabe[0]))) << 1) & 0xffffffff
    t = wort32 & maske
    ende = eingabe[0]
    clo = 32 - (~t & 0xffffffff).bit_length()
    for _ in range(64):
        ab = (index[clo] >> 20) & 0xff
        laenge = eingabe[ab + 1] & 0x1f
        cw = index[clo] & 0xfffff
        t1 = t >> (32 - laenge)
        if t1 <= cw:
            ab -= cw - t1
            return eingabe[ab + 1] >> 5, eingabe[ab + 1] & 0x1f
        ende += (index[clo] >> 28) & 0xf
        clo = ende
    return None

sbr_namen = [('T_HUFFMAN_ENV_1_5DB', 't_huffman_env_1_5db'),
             ('F_HUFFMAN_ENV_1_5DB', 'f_huffman_env_1_5db'),
             ('T_HUFFMAN_ENV_BAL_1_5DB', 't_huffman_env_bal_1_5db'),
             ('F_HUFFMAN_ENV_BAL_1_5DB', 'f_huffman_env_bal_1_5db'),
             ('T_HUFFMAN_ENV_3_0DB', 't_huffman_env_3_0db'),
             ('F_HUFFMAN_ENV_3_0DB', 'f_huffman_env_3_0db'),
             ('T_HUFFMAN_ENV_BAL_3_0DB', 't_huffman_env_bal_3_0db'),
             ('F_HUFFMAN_ENV_BAL_3_0DB', 'f_huffman_env_bal_3_0db'),
             ('T_HUFFMAN_NOISE_3_0DB', 't_huffman_noise_3_0db'),
             ('T_HUFFMAN_NOISE_BAL_3_0DB', 't_huffman_noise_bal_3_0db')]
hbuecher = []
for on, xn in sbr_namen:
    buch = paare('sbr_huffman.rs', on)
    ein = zahlen(x_tab('ixheaacd_%s_inp_table' % xn))
    idx = zahlen(x_tab('ixheaacd_%s_idx_table' % xn))
    for sym, (l, c) in enumerate(buch):
        got = x_hcod(ein, idx, c << (32 - l))
        if got != (sym, l):
            sys.exit('ABWEICHUNG SBR %s Symbol %d: libxaac %r' % (xn, sym, got))
    pruefe_code(on, buch, voll=False)  # einige PS-Buecher lassen Codes frei
    print('gleich %-28s %d Codewoerter' % (xn, len(buch)))
    hbuecher.append(buch)

# Huffman PS: libxaac als Baum (Bit 1 = unteres, 0 = oberes Byte, negativ =
# Blatt mit Wert - 64), wie ixheaacd_ssc_huff_dec.
def x_ps(baum, l, c):
    i = 0
    for b in range(l - 1, -1, -1):
        if i < 0:
            return None
        cw = baum[i] & 0xffff
        t = (cw & 0xff) if (c >> b) & 1 else (cw >> 8)
        i = t - 256 if t & 0x80 else t
    return i + 64 if i < 0 else None

for on, xn in (('HUFF_IID_DF', 'huff_iid_df'), ('HUFF_IID_DT', 'huff_iid_dt'),
               ('HUFF_IID_FINE_DF', 'huff_iid_df_fine'), ('HUFF_IID_FINE_DT', 'huff_iid_dt_fine'),
               ('HUFF_ICC_DF', 'huff_icc_df'), ('HUFF_ICC_DT', 'huff_icc_dt')):
    buch = paare('ps_huffman.rs', on)
    baum = [int(z, 0) for z in re.findall(r'-?0x[0-9a-fA-F]+', x_tab(xn))]
    lav = (len(buch) - 1) // 2
    for sym, (l, c) in enumerate(buch):
        got = x_ps(baum, l, c)
        if got != sym - lav:
            sys.exit('ABWEICHUNG PS %s Symbol %d: libxaac %r' % (on, sym, got))
    pruefe_code(on, buch, voll=False)  # einige PS-Buecher lassen Codes frei
    print('gleich %-28s %d Codewoerter' % (xn, len(buch)))
    hbuecher.append(buch)

# QMF-Fenster: libxaac Q31 (esbr_qmf_c, erste 640), mit Vorzeichen.
qmf = gleitzahlen(o_tab('sbr_qmf.rs', 'QMF_WINDOW'))
xq = [v / 2.0 ** 31 for v in zahlen(x_tab('esbr_qmf_c'))[:640]]
nahe('QMF-Fenster', qmf, xq, 2e-9)

# Rauschtabelle: libxaac Q11, gepackt Re<<16 | Im.
noise = gleitzahlen(o_tab('sbr_noise_table.rs', 'NOISE_TABLE'))
w16 = [int(z, 16) for z in re.findall(r'\(WORD32\)0x([0-9a-fA-F]{4})\b', x_tab('sbr_rand_ph'))]
w16 = [v - 0x10000 if v > 0x7fff else v for v in w16]
nahe('Rauschtabelle', noise, [v / 2048.0 for v in w16[:1024]], 1.0 / 2048)

# Glaettungsfilter: pvaac fuehrt es woertlich; h[0] = 1/3 ergaenzt auf 1.
hs = gleitzahlen(o_tab('sbr_env_adjust.rs', 'H_SMOOTH'))
pv = lies(P / 'sbr_envelope_calc_tbl.cpp') + lies(P / 'calc_sbr_envelope.cpp')
for v in hs[1:]:
    if '%.14f' % v not in pv:
        sys.exit('ABWEICHUNG h_smooth: %r fehlt in pvaac' % v)
if abs(sum(hs) - 1.0) > 1e-12:
    sys.exit('h_smooth summiert nicht zu 1')
print('gleich %-28s %d Eintraege (pvaac)' % ('h_smooth', len(hs)))

# Startfrequenz-Versatz je SBR-Abtastrate.
versatz = []
ofb = lies(O / 'src/sbr_freq_bands.rs')
for on, xn in (('OFF_16', '16k'), ('OFF_22', '22k'), ('OFF_24', '24k'), ('OFF_32', '32k'),
               ('OFF_44', '44_48_64'), ('OFF_64', '88_96')):
    a = zahlen(block(ofb, ofb.index('=', ofb.index('const %s:' % on)), '[', ']'))
    m = re.search(r'vector_offset_%s\[\]\s*=' % xn, esbr)
    versatz += gleich('Startversatz ' + xn, a, zahlen(block(esbr, m.end(), '{', '}')))

# PS-Konstanten.
hyb = []
for on, xn in (('G0_Q8', 'p8_13_20'), ('G12_Q2', 'p2_13_20'), ('G0_Q12', 'p12_13_34'),
               ('G1_Q8', 'p8_13_34'), ('G234_Q4', 'p4_13_34')):
    a = gleitzahlen(o_tab('ps_hybrid.rs', on))
    nahe('Hybrid ' + on, a, gleitzahlen(x_tab(xn)), 1e-9)
    hyb += a
iid = gleitzahlen(o_tab('ps_stereo.rs', 'IID_DB_COARSE'))
iidf = gleitzahlen(o_tab('ps_stereo.rs', 'IID_DB_FINE'))
rho = gleitzahlen(o_tab('ps_stereo.rs', 'ICC_RHO'))
for name, db, xn in (('IID grob', iid, 'scale_factors_flt'), ('IID fein', iidf, 'scale_factors_fine_flt')):
    c = [math.sqrt(2.0 / (1.0 + 10.0 ** (-v / 10.0))) for v in db]
    xs = gleitzahlen(x_tab(xn))
    if abs(c[0] - xs[0]) > abs(c[-1] - xs[0]):
        c = c[::-1]
    nahe(name, c, xs, 5e-6)
nahe('ICC alpha', [math.acos(v) / 2 for v in rho], gleitzahlen(x_tab('alphas')), 5e-6)
apa = gleitzahlen(o_tab('ps_decorr.rs', 'A'))
nahe('Allpass a', apa, gleitzahlen(x_tab('all_pass_link_decay_ser')), 1e-6)
q = gleitzahlen(o_tab('ps_decorr.rs', 'Q_FRACT'))
QPHI = 0.39
nahe('phi QMF', [math.cos(-math.pi * QPHI * (k + 0.5)) for k in range(64)],
     gleitzahlen(x_tab('qmf_fract_delay_phase_factor_re')), 5e-6)
for n, name in ((20, 'F_CENTER_20'), (34, 'F_CENTER_34')):
    fc = gleitzahlen(o_tab('ps_decorr.rs', name))
    xs = gleitzahlen(x_tab('frac_delay_phase_fac_qmf_sub_re_%d' % n))
    # libxaac ordnet die Teilbaender anders (Menge statt Reihenfolge) und
    # fuehrt fuer die zusammengefassten zwei bei 20 Baendern die Phase 1.
    for v in [w for w in xs if w != 1.0]:
        if min(abs(v - math.cos(math.pi * QPHI * f)) for f in fc) > 5e-6:
            sys.exit('ABWEICHUNG fcenter_%d: %r' % (n, v))
    print('gleich %-28s %d Werte' % (name, len(xs)))

bk20 = [int(v) for v in gleitzahlen(o_tab('ps_map.rs', 'B_K_20'))]
bk34 = [int(v) for v in gleitzahlen(o_tab('ps_map.rs', 'B_K_34'))]
grenzen = zahlen(x_tab('borders_group'))[10:]
bins = zahlen(x_tab('group_to_bin'))[10:]
# 20 Baender: ab Gruppe 10 ganze QMF-Baender 3..63.
x20 = [bins[g] for g in range(len(bins)) for _ in range(grenzen[g], grenzen[g + 1])]
gleich('b(k) 20, QMF 3..63', bk20[10:], x20)
m34 = [int(v) for v in re.findall(r'\b\d+\b', x_tab('bin_group_map_34').replace('NEGATE_IPD_MASK', ''))]
gleich('b(k) 34, Teilbaender', bk34[:32], m34[:32])

def fest(v):
    return [int(round(x * 2 ** 50)) for x in v]

h_start, h_flach = [0], []
for b in hbuecher:
    h_flach += [(l << 24) | c for l, c in b]
    h_start.append(len(h_flach))

def hole(fn, feldname):
    return 'pub fn %s(i: int64): int64 { return %s[i]; }' % (fn, feldname)

kopf = """// std/codec/aac_sbr_tables.lyx -- Tabellen von SBR und PS (#4177, #4178).
// Maschinell erzeugt von tools/aac_tabellen_erzeugen.py, nicht von Hand aendern.
// Herkunft und Lizenz: std/codec/aac_tables.LICENSE.
// Gleitwerte stehen als round(v * 2^50).

unit std.codec.aac_sbr_tables;
"""
huff_api = """// Buch 0..9 SBR (t/f env 1.5, t/f bal 1.5, t/f env 3.0, t/f bal 3.0, t noise,
// t noise bal), 10..15 PS (IID df/dt, IID fein df/dt, ICC df/dt).
// Eintrag (length << 24) | code.
pub fn AacSbrHuffCount(book: int64): int64 { return _sbrHuffStart[book + 1] - _sbrHuffStart[book]; }
pub fn AacSbrHuffEntry(book: int64, idx: int64): int64 { return _sbrHuff[_sbrHuffStart[book] + idx]; }"""
aus = [kopf,
       feld('_sbrHuffStart', h_start), feld('_sbrHuff', h_flach, True),
       feld('_sbrQmf', fest(qmf)), feld('_sbrNoise', fest(noise)), feld('_sbrSmooth', fest(hs)),
       feld('_sbrOffset', versatz),
       feld('_psHybrid', fest(hyb)), feld('_psIid', [int(v) for v in iid]),
       feld('_psIidFein', [int(v) for v in iidf]),
       feld('_psRho', fest(rho)), feld('_psAllpass', fest(apa)), feld('_psQ', fest(q)),
       feld('_psBk20', bk20), feld('_psBk34', bk34),
       huff_api,
       hole('AacSbrQmfWindow', '_sbrQmf'), hole('AacSbrNoise', '_sbrNoise'), hole('AacSbrSmooth', '_sbrSmooth'),
       hole('AacSbrStartOffset', '_sbrOffset'), hole('AacPsHybrid', '_psHybrid'), hole('AacPsIidDb', '_psIid'),
       hole('AacPsIidFineDb', '_psIidFein'), hole('AacPsRho', '_psRho'), hole('AacPsAllpassA', '_psAllpass'),
       hole('AacPsAllpassQ', '_psQ'), hole('AacPsBand20', '_psBk20'), hole('AacPsBand34', '_psBk34')]
SBRZIEL.write_text('\n'.join(aus) + '\n', encoding='utf-8')
print('geschrieben', SBRZIEL, len(h_flach), 'Huffman-Eintraege')
