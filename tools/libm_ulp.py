#!/usr/bin/env python3
"""Gitter und korrekt gerundete Sollwerte fuer tests/libm_ulp_test.lyx (#2900).

  libm_ulp.py            erzeugt tests/data/libm/ulp.kat mit den Schranken aus
                         docs/libm-genauigkeit.md bzw. SCHRANKEN unten
Zeile: "<kennung> <x-bits> <y-bits> <soll-bits> <schranke>" (hex, 16 Stellen).
Sollwerte aus mpmath (60 Stellen), auf f64 gerundet.
"""
import ctypes, math, random, struct, sys, pathlib
import mpmath as mp

mp.mp.prec = 1400
INF, NAN = float("inf"), float("nan")
MINSUB, MAXF = 5e-324, 1.7976931348623157e308

def bits(x):
    return struct.unpack("<Q", struct.pack("<d", x))[0]

def rund(v):
    """mpf -> naechstes f64, auch im subnormalen Bereich."""
    if v == 0: return 0.0
    if v > mp.mpf(MAXF) * (1 + mp.mpf(2) ** -54): return INF
    if v < -mp.mpf(MAXF) * (1 + mp.mpf(2) ** -54): return -INF
    if abs(v) < mp.mpf(2) ** -1021:                # Raster der Subnormalen
        n = math.ldexp(int(mp.nint(mp.ldexp(abs(v), 1074))), -1074)
    else:
        m, e = mp.frexp(abs(v))
        n = math.ldexp(int(mp.nint(mp.ldexp(m, 53))), int(e) - 53)
    return -n if v < 0 else n

def cbrt(x): return mp.sign(x) * mp.cbrt(abs(x))

def gitter(lo, hi, n, rnd):
    return [rnd.uniform(lo, hi) for _ in range(n)]

def loggitter(e0, e1, n, rnd):
    return [rnd.choice((1, -1)) * 10 ** rnd.uniform(e0, e1) for _ in range(n)]

def pos(l): return [abs(v) for v in l]

def faelle():
    rnd = random.Random(2900)
    null = [0.0, -0.0]
    klein = null + [MINSUB, -MINSUB, 1e-300, -1e-300, 1e-8, -1e-8]
    normal = [0.1, 0.5, 1.0, 2.0, 3.0, 100.0, 1000.0]
    normal += [-v for v in normal]
    trig = klein + normal + gitter(-10, 10, 120, rnd) + loggitter(0, 308, 120, rnd) \
        + [10.0 ** k for k in range(9, 19)] + [8388607.9, 8388608.0, MAXF, -MAXF] \
        + [float(k) * (math.pi / 2) for k in (1, 2, 3, 100, 12345, 1 << 22, 1 << 40, 1 << 60)] \
        + [5.319372648326541e255]                      # schwerster Ausloeschungsfall
    nahe1 = [1.0, 1.0 - 2**-53, 1.0 + 2**-52, 0.999, 1.001, 0.70710678118654757, 1.4142135623730951]
    logx = [MINSUB, 1e-310, 2.2250738585072014e-308, MAXF] + nahe1 + pos(normal) \
        + pos(loggitter(-300, 300, 120, rnd)) + gitter(0.5, 2.0, 80, rnd)
    expx = klein + normal[:5] + gitter(-30, 30, 120, rnd) + gitter(-745, 709, 80, rnd) \
        + [709.78, -708.4, -740.0, -745.1]
    atx = klein + normal + gitter(-3, 3, 100, rnd) + loggitter(-10, 20, 60, rnd) \
        + [0.4375, 0.6875, 1.1875, 2.4375, MAXF, -MAXF]
    einh = klein + [1.0, -1.0, 0.5, -0.5, 0.999999, -0.999999, 1.0 - 2**-53, 0.975] + gitter(-1, 1, 120, rnd)
    hyp = klein + normal[:6] + gitter(-1, 1, 80, rnd) + gitter(-30, 30, 80, rnd) + [20.5, -20.5, 40.0, 700.0, -700.0, 710.0]
    einstellig = [
        ("sin", trig, mp.sin), ("cos", trig, mp.cos), ("tan", trig, mp.tan),
        ("exp", expx, mp.exp), ("log", logx, mp.log),
        ("log2", logx + [8.0, 1024.0], lambda v: mp.log(v, 2)), ("log10", logx, mp.log10),
        ("atan", atx, mp.atan), ("asin", einh, mp.asin), ("acos", einh, mp.acos),
        ("sqrt", pos(klein) + logx, mp.sqrt),
        ("exp2", klein + gitter(-1000, 1000, 100, rnd), lambda v: mp.power(2, v)),
        ("exp10", klein + gitter(-300, 300, 100, rnd), lambda v: mp.power(10, v)),
        ("expm1", hyp, mp.expm1),
        ("log1p", klein + gitter(-0.999, 3, 120, rnd) + pos(loggitter(-20, 100, 60, rnd)), mp.log1p),
        ("cbrt", klein + normal + loggitter(-300, 300, 100, rnd), cbrt),
        ("sinh", hyp, mp.sinh), ("cosh", hyp, mp.cosh), ("tanh", hyp, mp.tanh),
        ("asinh", hyp + loggitter(0, 300, 40, rnd), mp.asinh),
        ("acosh", [1.0, 1.0 + 2**-52, 1.001, 2.0, 1e9, 1e300] + gitter(1, 10, 80, rnd), mp.acosh),
        ("atanh", klein + gitter(-0.999, 0.999, 100, rnd) + [0.999999999], mp.atanh),
    ]
    for name, xs, f in einstellig:
        for x in xs:
            if x == 0.0:
                if name in ("cos", "exp", "exp2", "exp10", "cosh"): s = 1.0
                elif name in ("log", "log2", "log10"): s = -INF
                elif name == "acos": s = math.pi / 2
                elif name == "acosh": continue
                else: s = x                            # ungerade: Vorzeichen bleibt
            elif name == "atanh" and abs(x) == 1: continue
            else:
                s = rund(f(mp.mpf(x)))
            yield name, x, 0.0, s
    for x in (INF, -INF, NAN):
        for name in ("sin", "cos", "tan"):
            yield name, x, 0.0, NAN
    for name, x, s in (("exp", INF, INF), ("exp", -INF, 0.0), ("exp", NAN, NAN),
                       ("log", INF, INF), ("log", -1.0, NAN), ("log", NAN, NAN),
                       ("log2", -1.0, NAN), ("log10", -1.0, NAN),
                       ("atan", INF, math.pi / 2), ("atan", -INF, -math.pi / 2), ("atan", NAN, NAN)):
        yield name, x, 0.0, s
    # Sonderwerte jeder einstelligen Funktion (C99 Annex F).
    h = math.pi / 2
    sonder = {                     # (+Inf, -Inf, NaN ergibt immer NaN)
        "exp2": (INF, 0.0), "exp10": (INF, 0.0), "expm1": (INF, -1.0),
        "log2": (INF, NAN), "log10": (INF, NAN), "log1p": (INF, NAN),
        "sqrt": (INF, NAN), "cbrt": (INF, -INF), "asin": (NAN, NAN), "acos": (NAN, NAN),
        "sinh": (INF, -INF), "cosh": (INF, INF), "tanh": (1.0, -1.0),
        "asinh": (INF, -INF), "acosh": (INF, NAN), "atanh": (NAN, NAN),
    }
    for name, (p, m) in sonder.items():
        yield name, INF, 0.0, p
        yield name, -INF, 0.0, m
        yield name, NAN, 0.0, NAN
    for name, x, s in (("log", -INF, NAN), ("asin", 2.0, NAN), ("acos", -2.0, NAN),
                       ("acosh", 0.5, NAN), ("atanh", 1.0, INF), ("atanh", -1.0, -INF),
                       ("atanh", 2.0, NAN), ("log1p", -1.0, -INF), ("log1p", -2.0, NAN),
                       ("log2", -INF, NAN), ("sqrt", -1.0, NAN)):
        yield name, x, 0.0, s
    # pow: die Sonderfaelle entscheidet glibc.
    c = ctypes.CDLL("libm.so.6").pow
    c.restype, c.argtypes = ctypes.c_double, [ctypes.c_double] * 2
    werte = [0.0, -0.0, 1.0, -1.0, 2.0, -2.0, 0.5, -0.5, 3.0, -3.0, INF, -INF, NAN,
             MINSUB, -MINSUB, -1e-200, MAXF, -MAXF]
    for x in werte:
        for y in werte:
            yield "pow", x, y, c(x, y)
    # Ganze Exponenten: bitgenau (Schranke 0).
    for k in range(-1074, 1024):
        yield "exp2", float(k), 0.0, math.ldexp(1.0, k), 0
    for k in range(-22, 23):
        s = rund(mp.mpf(10) ** k)
        yield "exp10", float(k), 0.0, s, 0
        yield "pow", 10.0, float(k), s, 0
    for x in range(-20, 21):
        for k in range(0, 21):
            if x != 0 and abs(x ** k) <= 2 ** 53:
                yield "pow", float(x), float(k), float(x ** k), 0
    yield "atan2", -1e-300, 1e300, -0.0
    spez = [0.0, -0.0, 1.0, -1.0, INF, -INF, NAN]
    for y in spez:
        for x in spez:
            yield "atan2", y, x, math.atan2(y, x)
    paare = [(1.0, 2.0), (0.1, 3.0), (1e-300, 1e300), (1e300, 1e-300), (-1.0, -1e-9)]
    paare += [(rnd.uniform(-100, 100), rnd.uniform(-100, 100)) for _ in range(150)]
    for y, x in paare:
        yield "atan2", y, x, rund(mp.atan2(mp.mpf(y), mp.mpf(x)))
    pw = [(2.0, 0.5), (3.0, 0.1), (2.0, 10.0), (10.0, -2.0), (1.0001, 100000.5), (0.5, 1074.0)]
    pw += [(rnd.uniform(0.01, 10), rnd.uniform(-20, 20)) for _ in range(150)]
    pw += [(rnd.uniform(1e-3, 1e3), rnd.uniform(-100, 100)) for _ in range(50)]
    for x, y in pw:
        yield "pow", x, y, rund(mp.power(mp.mpf(x), mp.mpf(y)))

def main():
    ziel = pathlib.Path(__file__).resolve().parent.parent / "tests/data/libm/ulp.kat"
    schranken = {}
    tab = ziel.parent / "schranken.txt"
    if tab.exists():
        for z in tab.read_text().split("\n"):
            if z.strip(): k, v = z.split(); schranken[k] = int(v)
    with ziel.open("w") as f:
        for name, x, y, s, *genau in faelle():
            f.write(f"{name} {bits(x):016x} {bits(y):016x} {bits(s):016x} {genau[0] if genau else schranken.get(name, 1 << 62):x}\n")

if __name__ == "__main__":
    main()
