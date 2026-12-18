#!/usr/bin/env python3
# Referenz zu stats_fuzz.lyx. Ganzzahlig: Mittel und Varianz schneiden gegen
# null ab, die Varianz ist die der Grundgesamtheit um das abgeschnittene Mittel,
# der Median ist das obere mittlere Element. std/stats.lyx dokumentiert diesen
# Vertrag NICHT: die Referenz haelt fuer Median und Varianz das heutige
# Verhalten fest.
import sys, math
def div(a, b): return abs(a) // b if a >= 0 else -(abs(a) // b)
z = [l.split() for l in open(sys.argv[1]) if l.strip()]
assert len(z) == 800, "Zeilenzahl %d statt 800" % len(z)
fehler = 0
for e, r in zip(z[0::2], z[1::2]):
    x = [int(v) for v in e[1:]]
    n, s = len(x), sum(x)
    m = div(s, n)
    var = sum((v - m) ** 2 for v in x) // n
    soll = [s, min(x), max(x), m, max(x) - min(x), sum(v * v for v in x), var,
            math.isqrt(var), sorted(x)[n // 2]]
    ist = [int(v) for v in r[1:]]
    if ist != soll:
        fehler += 1
        if fehler <= 3: print("Abweichung n=%d: ist=%s soll=%s" % (n, ist, soll))
sys.exit(1 if fehler else 0)
