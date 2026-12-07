#!/usr/bin/env python3
"""tests/lib/lyu_stempel_setzen.py — den Erzeugervermerk einer .lyu austauschen.

Nur fuer Tests: setzt den Eintrag der Art 14 (#2783) auf einen anderen Stand,
auch mit anderer Textlaenge. Die beiden Laengenfelder werden dabei mitgezogen --
genau daran scheitert ein naiver Austausch, und genau das soll geprueft werden.

Aufruf:  lyu_stempel_setzen.py <datei.lyu> <neuer-stand>
Ausgabe: UMGESCHRIEBEN oder MARKE-FEHLT
"""
import re
import struct
import sys

def main() -> int:
    if len(sys.argv) != 3:
        print("AUFRUF-FALSCH")
        return 2
    p = sys.argv[1]
    neu = sys.argv[2].encode()
    with open(p, "rb") as f:
        d = bytearray(f.read())
    i = 0
    while True:
        i = d.find(b"\x0e", i)
        if i < 0 or i + 9 > len(d):
            print("MARKE-FEHLT")
            return 1
        laenge = struct.unpack_from("<I", d, i + 1)[0]
        if laenge < 6 or i + 5 + laenge > len(d):
            i += 1
            continue
        nl = struct.unpack_from("<H", d, i + 5)[0]
        tl = struct.unpack_from("<H", d, i + 7)[0]
        if nl != 0 or tl != laenge - 4:
            i += 1
            continue
        text = bytes(d[i + 9:i + 9 + tl])
        if not re.fullmatch(rb"[0-9]+\.[0-9]+\.[0-9]+[A-Z]+", text):
            i += 1
            continue
        kopf = bytearray(b"\x0e")
        kopf += struct.pack("<I", 4 + len(neu))
        kopf += struct.pack("<H", 0)
        kopf += struct.pack("<H", len(neu))
        d[i:i + 5 + laenge] = kopf + neu
        with open(p, "wb") as f:
            f.write(bytes(d))
        print("UMGESCHRIEBEN")
        return 0

if __name__ == "__main__":
    sys.exit(main())
