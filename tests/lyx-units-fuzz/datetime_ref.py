#!/usr/bin/env python3
# Referenz zu datetime_fuzz.lyx.
import sys, calendar, datetime
n = fehler = 0
for l in open(sys.argv[1]):
    v = [int(x) for x in l.split()]
    if not v: continue
    n += 1
    y, mo, tg, h, mi, s = v[:6]
    try:
        d = datetime.datetime(y, mo, tg, h, mi, s)
    except ValueError:
        if v[6] != 0:
            fehler += 1
            if fehler <= 3: print("Abweichung: IsValidDate(%d,%d,%d) wahr" % (y, mo, tg))
        continue
    iso = d.isocalendar()
    soll = [1, calendar.timegm(d.timetuple()), y, mo, tg, h, mi, s,
            d.isoweekday() % 7, d.timetuple().tm_yday, iso[1], iso[0]]
    if v[6:] != soll:
        fehler += 1
        if fehler <= 3: print("Abweichung %s: ist=%s soll=%s" % (d, v[6:], soll))
assert n == 1500, "Zeilenzahl %d statt 1500" % n
sys.exit(1 if fehler else 0)
