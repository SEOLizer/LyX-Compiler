#!/usr/bin/env python3
# Referenz zu zlib_fuzz.lyx: Pruefsummen und das KOMPRESSAT selbst muss Pythons
# zlib/gzip zum Original entpacken.
import sys, zlib, gzip
n = fehler = schmutzig = 0
for l in open(sys.argv[1]):
    f = l.rstrip("\n").split(" ")
    if not l.strip(): continue
    n += 1
    if f[0] == "D":
        n -= 1
        schmutzig += 1
        try:
            ok = zlib.decompress(bytes.fromhex(f[1])) == b"hallo hallo hallo"
        except zlib.error:
            ok = False
        # #3563 behoben: das Kompressat in einen mit 0xFF vorbelegten Puffer
        # muss Pythons zlib zum Original entpacken.
        if not ok:
            fehler += 1
            print("Abweichung: Kompressat in einen nicht genullten Puffer (#3563)")
        continue
    ein = bytes.fromhex(f[0])
    try:
        assert int(f[1]) & 0xFFFFFFFF == zlib.crc32(ein), "crc32 %s" % f[1]
        assert int(f[2]) & 0xFFFFFFFF == zlib.adler32(ein), "adler32 %s" % f[2]
        zl = int(f[3]); assert zl > 0, "zlib rc %d" % zl
        assert zlib.decompress(bytes.fromhex(f[4])) == ein, "zlib-Strom"
        gl = int(f[5]); assert gl > 0, "gzip rc %d" % gl
        assert gzip.decompress(bytes.fromhex(f[6])) == ein, "gzip-Strom"
    except Exception as e:
        fehler += 1
        if fehler <= 3: print("Abweichung Fall %d (len %d): %r" % (n, len(ein), e))
assert n == 60 and schmutzig == 1, "Zeilenzahl %d/%d statt 60/1" % (n, schmutzig)
sys.exit(1 if fehler else 0)
