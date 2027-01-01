#!/usr/bin/env python3
# Erzeugt mb.lyx (aes_enc/dec2/4_block, 571..574), ctr.lyx (AES256CTR) und die
# Erwartungen exp.txt/ctr_exp.txt (cryptography, FIPS-197) nach argv[1].
# Genutzt von tests/arm64_aes_mehrblock_2873_test.sh (qemu) und
# tests/win_ci/bauen.sh (windows-arm64, #3290).
import sys, os, random
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
T = sys.argv[1]
rnd = random.Random(2873)
SBOX = None
def gmul(a, b):
    r = 0
    for _ in range(8):
        if b & 1: r ^= a
        hi = a & 0x80; a = (a << 1) & 0xFF
        if hi: a ^= 0x1B
        b >>= 1
    return r
def sbox():
    s = [0]*256
    for x in range(256):
        inv = 0
        if x:
            for y in range(1, 256):
                if gmul(x, y) == 1: inv = y; break
        b = inv
        r = inv
        for _ in range(4):
            r = ((r << 1) | (r >> 7)) & 0xFF
            b ^= r
        s[x] = b ^ 0x63
    return s
S = sbox()
def expand(key):
    nk = len(key)//4; nr = nk + 6
    w = [list(key[4*i:4*i+4]) for i in range(nk)]
    rc = 1
    for i in range(nk, 4*(nr+1)):
        t = list(w[i-1])
        if i % nk == 0:
            t = t[1:] + t[:1]
            t = [S[b] for b in t]
            t[0] ^= rc
            rc = gmul(rc, 2)
        elif nk > 6 and i % nk == 4:
            t = [S[b] for b in t]
        w.append([w[i-nk][j] ^ t[j] for j in range(4)])
    rk = []
    for r in range(nr+1):
        rk.append(bytes(sum(w[4*r:4*r+4], [])))
    return rk, nr
def invmix(col):
    # InvMixColumns auf EINE 16-Byte-Rundenschluessel-Zeile (4 Spalten)
    out = []
    for c in range(4):
        a = col[4*c:4*c+4]
        out += [gmul(a[0],14)^gmul(a[1],11)^gmul(a[2],13)^gmul(a[3],9),
                gmul(a[0],9)^gmul(a[1],14)^gmul(a[2],11)^gmul(a[3],13),
                gmul(a[0],13)^gmul(a[1],9)^gmul(a[2],14)^gmul(a[3],11),
                gmul(a[0],11)^gmul(a[1],13)^gmul(a[2],9)^gmul(a[3],14)]
    return bytes(out)
def drk_of(rk, nr):
    d = [rk[nr]] + [invmix(rk[nr-i]) for i in range(1, nr)] + [rk[0]]
    return d
keys = {16: 10, 24: 12, 32: 14}
cases = []
for klen in (16, 24, 32):
    key = bytes(rnd.getrandbits(8) for _ in range(klen))
    rk, nr = expand(key)
    enc = Cipher(algorithms.AES(key), modes.ECB())
    blocks = [bytes(rnd.getrandbits(8) for _ in range(16)) for _ in range(4)]
    e = enc.encryptor(); ct = [e.update(b) + b"" for b in blocks]
    cases.append((klen, nr, rk, drk_of(rk, nr), blocks, ct))
# Ein FIPS-197-Anhang-C-Vektor (AES-128, C.1) als fester Anker
fk = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
frk, fnr = expand(fk)
fpt = bytes.fromhex("00112233445566778899aabbccddeeff")
fct = bytes.fromhex("69c4e0d86a7b0430d8cdb78070b4c55a")
assert Cipher(algorithms.AES(fk), modes.ECB()).encryptor().update(fpt) == fct
assert expand(fk)[0][fnr] == bytes.fromhex("13111d7fe3944a17f307a78b4d2b30c5")   # FIPS 197 C.1, Rundenschluessel 10
L = ["import std.alloc;", "fn main(): int64 {",
     "  var rk: int64 := alloc(240);", "  var drk: int64 := alloc(240);",
     "  var io: int64 := alloc(64);", "  var i: int64 := 0;"]
exp = []
def pokebytes(addr, data):
    for i, x in enumerate(data): L.append("  poke8(%s + %d, %d);" % (addr, i, x))
def pr_out(n):
    L.append("  i := 0; while (i < %d) { PrintLn(peek8(io + i)); i += 1; }" % n)
for (klen, nr, rk, drk, blocks, ct) in cases:
    for r in range(nr+1):
        pokebytes("rk + %d" % (16*r), rk[r])
        pokebytes("drk + %d" % (16*r), drk[r])
    # enc2 / enc4 (Eingabe = Klartext, erwartet = Chiffrat)
    for name, n in (("aes_enc2_block", 2), ("aes_enc4_block", 4)):
        pokebytes("io", b"".join(blocks[:n]))
        L.append("  %s(io, io, rk, %d);" % (name, nr))   # in place
        pr_out(16*n)
        exp += [str(b) for b in b"".join(ct[:n])]
    for name, n in (("aes_dec2_block", 2), ("aes_dec4_block", 4)):
        pokebytes("io", b"".join(ct[:n]))
        L.append("  %s(io, io, drk, %d);" % (name, nr))
        pr_out(16*n)
        exp += [str(b) for b in b"".join(blocks[:n])]   # Entschluesselung der Chiffrate = Klartexte
L += ["  return 0;", "}"]
open(os.path.join(T, "mb.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(exp) + "\n")
# Gegenprobe der Erwartung gegen den Anker: das Chiffrat von FIPS-197 C.1 steht im Test
open(os.path.join(T, "anker.txt"), "w").write(fct.hex() + "\n")
# Einzelprogramme fuer die Zaehlung im Erzeugnis
for nm, call in (("enc4", "aes_enc4_block(io, io, rk, 14);"), ("dec2", "aes_dec2_block(io, io, drk, 14);")):
    open(os.path.join(T, nm + ".lyx"), "w").write("\n".join([
        "import std.alloc;", "fn main(): int64 {",
        "  var rk: int64 := alloc(240);", "  var drk: int64 := alloc(240);",
        "  var io: int64 := alloc(64);", "  " + call, "  return 0;", "}"]) + "\n")
# CTR-Ende-zu-Ende ueber std.crypto.aes.AES256CTR: 77 Byte = ein Vierer (64) plus Rest,
# damit der Mehrblockweg UND der Einzelblockrest laufen. Erwartung: cryptography CTR.
ckey = bytes(rnd.getrandbits(8) for _ in range(32))
civ = bytes(rnd.getrandbits(8) for _ in range(16))
cin = bytes(rnd.getrandbits(8) for _ in range(77))
cenc = Cipher(algorithms.AES(ckey), modes.CTR(civ)).encryptor()
cexp = cenc.update(cin) + cenc.finalize()
def pokes(addr, data):
    return ["  poke8(%s + %d, %d);" % (addr, i, x) for i, x in enumerate(data)]
CL = ["import std.alloc;", "import std.crypto.aes;", "fn main(): int64 {",
      "  var key: int64 := alloc(32);", "  var iv: int64 := alloc(16);",
      "  var inb: int64 := alloc(96);", "  var outb: int64 := alloc(96);", "  var i: int64 := 0;"]
CL += pokes("key", ckey) + pokes("iv", civ) + pokes("inb", cin)
CL += ["  AES256CTR(key, iv, inb, 77, outb);",
       "  i := 0; while (i < 77) { PrintLn(peek8(outb + i)); i += 1; }",
       "  return 0;", "}"]
open(os.path.join(T, "ctr.lyx"), "w").write("\n".join(CL) + "\n")
open(os.path.join(T, "ctr_exp.txt"), "w").write("\n".join(str(b) for b in cexp) + "\n")
