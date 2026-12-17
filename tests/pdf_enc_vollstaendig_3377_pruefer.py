# Pruefer fuer #3377: entschluesselt JEDEN Strom und JEDE Zeichenkette einer PDF-Datei mit dem
# Benutzerkennwort (RC4-128/R3, AESV2/R4, AESV3/R6) und prueft die Marken. Unabhaengig von
# poppler: pdftotext liest nur, was es braucht (Seitentext), nicht Fonts, Bilder, Anhaenge.
# Aufruf: python3 -I pruefer.py <datei> <kennwort> <rc4|aes128|aes256>
# Ausgabe: je Zeile "OK <was>" oder "FEHLT <was>" bzw. "KLARTEXT <was>"; Exit 0 nur ohne Fehler.
import re, sys, hashlib, zlib
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

d = open(sys.argv[1], "rb").read(); pw = sys.argv[2].encode(); typ = sys.argv[3]
PAD = bytes.fromhex("28BF4E5E4E758A4164004E56FFFA01082E2E00B6D0683E802F0CA9FE6453697A")

def rc4(k, data):
    S = list(range(256)); j = 0
    for i in range(256):
        j = (j + S[i] + k[i % len(k)]) & 255; S[i], S[j] = S[j], S[i]
    i = j = 0; o = bytearray()
    for b in data:
        i = (i + 1) & 255; j = (j + S[i]) & 255; S[i], S[j] = S[j], S[i]
        o.append(b ^ S[(S[i] + S[j]) & 255])
    return bytes(o)

def cbc(key, iv, data, dec=True, pad=True):
    c = Cipher(algorithms.AES(key), modes.CBC(iv)); x = c.decryptor() if dec else c.encryptor()
    r = x.update(data) + x.finalize()
    if dec and pad:
        n = r[-1]; assert 1 <= n <= 16 and r.endswith(bytes([n]) * n), "Auffuellung"; r = r[:-n]
    return r

def hash2b(p, salt, u=b""):
    k = hashlib.sha256(p + salt + u).digest(); i = 0
    while True:
        k1 = (p + k + u) * 64
        e = cbc(k[:16], k[16:32], k1, dec=False, pad=False)
        m = sum(e[:16]) % 3
        k = (hashlib.sha256, hashlib.sha384, hashlib.sha512)[m](e).digest(); i += 1
        if i >= 64 and e[-1] <= i - 32: return k[:32]

enc = re.search(rb"/Filter /Standard(.*?)>>\s*endobj", d, re.S).group(1)
def hexv(n): return bytes.fromhex(re.search(rb"/" + n + rb" <([0-9A-Fa-f]*)>", enc).group(1).decode())
perm = int(re.search(rb"/P (-?\d+)", enc).group(1)) & 0xFFFFFFFF
fid = bytes.fromhex(re.search(rb"/ID \[<([0-9A-Fa-f]+)>", d).group(1).decode())
if typ == "aes256":
    U = hexv(b"U"); UE = hexv(b"UE")
    assert hash2b(pw, U[32:40]) == U[:32], "Benutzerkennwort passt nicht (R6)"
    fkey = cbc(hash2b(pw, U[40:48]), bytes(16), UE, pad=False)
else:
    O = hexv(b"O"); h = hashlib.md5((pw + PAD)[:32] + O + perm.to_bytes(4, "little") + fid).digest()
    for _ in range(50): h = hashlib.md5(h[:16]).digest()
    fkey = h[:16]

def okey(n):
    if typ == "aes256": return fkey
    base = fkey + n.to_bytes(3, "little") + b"\0\0" + (b"sAlT" if typ == "aes128" else b"")
    return hashlib.md5(base).digest()[:16]
def dec(n, b):
    if typ == "rc4": return rc4(okey(n), b)
    assert len(b) >= 32 and len(b) % 16 == 0, "AES-Laenge %d" % len(b)
    return cbc(okey(n), b[:16], b[16:])

fehler = 0
def meld(ok, was):
    global fehler
    print(("OK " if ok else "FEHLT ") + was)
    if not ok: fehler += 1

strings = []; streams = {}
for m in re.finditer(rb"(\d+) 0 obj\n(.*?)\nendobj", d, re.S):
    n = int(m.group(1)); body = m.group(2)
    if b"/Filter /Standard" in body: continue
    i = body.find(b"stream\n")
    head = body if i < 0 else body[:i]
    if re.search(rb"\((?!/F0 10 Tf)", head) and not re.search(rb"\(\)", head):   # Literal-Zeichenketten
        print("KLARTEXT Objekt %d: %r" % (n, head[:80])); fehler += 1
    for h in re.finditer(rb"<([0-9A-Fa-f]{2,})>", head):
        if b"<<" in head[max(0, h.start() - 1):h.start() + 1]: continue
        try: strings.append((n, dec(n, bytes.fromhex(h.group(1).decode()))))
        except Exception as e: print("FEHLER Objekt %d Zeichenkette: %s" % (n, e)); fehler += 1
    if i >= 0:
        mm = re.search(rb"/Length (\d+)", head); L = int(mm.group(1))
        raw = body[i + 7:i + 7 + L]
        try: streams[n] = (head, dec(n, raw))
        except Exception as e: print("FEHLER Objekt %d Strom: %s" % (n, e)); fehler += 1

alle = b"\n".join(s for _, s in strings)
for marke in sys.argv[4:]:
    meld(marke.encode() in alle, "Zeichenkette " + marke)
def strm(was, pred):
    meld(any(pred(h, s) for h, s in streams.values()), "Strom " + was)
strm("Anhang", lambda h, s: s == b"XQANHANGINHALT")
strm("Bild (Flate -> 48 x 0x5A)", lambda h, s: b"/Subtype /Image" in h and zlib.decompress(s) == b"\x5a" * 48)
strm("TrueType-Font (FontFile2)", lambda h, s: b"/Length1" in h and s[:4] == b"\x00\x01\x00\x00")
strm("ToUnicode", lambda h, s: b"begincmap" in s and b"endbfchar" in s)
strm("XObject", lambda h, s: b"/Subtype /Form" in h and b" re" in s and b"BBox [0 0 50" in h)
strm("AcroForm-Erscheinung", lambda h, s: b"0.5 w 0 0 1 1 re S" in s)
strm("XMP", lambda h, s: b"/Metadata" in h and b"XQTITEL" in s)
strm("Seiteninhalt", lambda h, s: b"XQTEXT" in s)
meld(len(streams) >= 10, "alle %d Straeme entschluesselt" % len(streams))
sys.exit(1 if fehler else 0)
