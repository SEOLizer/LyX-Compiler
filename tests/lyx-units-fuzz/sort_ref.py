#!/usr/bin/env python3
# Referenz zu sort_fuzz.lyx: geordnet + gleiche Elemente (== sorted) und
# idempotent (zweites Sortieren aendert nichts).
import sys
z = [l.split() for l in open(sys.argv[1]) if l.strip()]
assert len(z) == 600, "Zeilenzahl %d statt 600" % len(z)
fehler = 0
for e, s, t in zip(z[0::3], z[1::3], z[2::3]):
    ein, aus, zwei = ([int(x) for x in r[1:]] for r in (e, s, t))
    if aus != sorted(ein) or zwei != aus:
        fehler += 1
        if fehler <= 3: print("Abweichung: ein=%s aus=%s" % (ein[:12], aus[:12]))
sys.exit(1 if fehler else 0)
