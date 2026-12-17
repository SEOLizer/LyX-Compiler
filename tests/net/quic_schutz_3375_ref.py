#!/usr/bin/env python3
# Unabhaengige Referenz fuer tests/quic_schutz_3375_test.sh (#3375): HKDF/AES-GCM/
# AES-ECB aus hmac, hashlib und cryptography, KEINE Zeile aus std/net/quic.lyx.
# Aufruf: quic_schutz_3375_ref.py PAKETDATEI   -> schreibt das Paket, druckt "name=wert"
import hmac, hashlib, sys
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM


def ext(salt, ikm): return hmac.new(salt, ikm, hashlib.sha256).digest()


def exp(prk, info, n):
    t, o, i = b"", b"", 1
    while len(o) < n:
        t = hmac.new(prk, t + info + bytes([i]), hashlib.sha256).digest(); o += t; i += 1
    return o[:n]


def lab(sec, l, n):
    full = b"tls13 " + l
    return exp(sec, n.to_bytes(2, "big") + bytes([len(full)]) + full + b"\0", n)


def keys(s): return lab(s, b"quic key", 16), lab(s, b"quic iv", 12), lab(s, b"quic hp", 16)


def mask(hp, sample): return Cipher(algorithms.AES(hp), modes.ECB()).encryptor().update(sample)[:5]


def hdrprot(pkt, pnoff, pnlen, hp, entschuetzen=False):
    p = bytearray(pkt)
    m = mask(hp, bytes(p[pnoff + 4:pnoff + 20]))
    low = 0x0f if p[0] & 0x80 else 0x1f
    if entschuetzen:
        p[0] ^= m[0] & low
        pnlen = (p[0] & 3) + 1
    else:
        p[0] ^= m[0] & low
    for i in range(pnlen):
        p[pnoff + i] ^= m[1 + i]
    return bytes(p)


def pnlen_von(erstes): return (erstes & 3) + 1


def decode(largest, tr, n):
    exp_ = largest + 1; win = 1 << (n * 8); h = win // 2; m = win - 1
    c = (exp_ & ~m) | tr
    if c <= exp_ - h and c < (1 << 62) - win: return c + win
    if c > exp_ + h and c >= win: return c - win
    return c


out = {}
salt = bytes.fromhex("38762cf7f55934b34d179ae6a4c80cadccbb7f0a")
dcid = bytes.fromhex("8394c8f03e515708")
ini = ext(salt, dcid)
cs, ss = lab(ini, b"client in", 32), lab(ini, b"server in", 32)
ck, civ, chp = keys(cs); sk, siv, shp = keys(ss)
for n, v in (("c_secret", cs), ("c_key", ck), ("c_iv", civ), ("c_hp", chp),
             ("s_secret", ss), ("s_key", sk), ("s_iv", siv), ("s_hp", shp)):
    print(n + "=" + v.hex())
s5 = bytes.fromhex("9ac312a7f877468ebe69422748ad00a15443f18203a07d6060f688f30f21632b")
n5 = lab(s5, b"quic ku", 32); n6 = lab(n5, b"quic ku", 32)
k6, iv6, _ = keys(n5)
print("ku=" + n5.hex()); print("ku2=" + n6.hex()); print("ku_key=" + k6.hex()); print("ku_iv=" + iv6.hex())
print("mask_client=" + mask(chp, bytes.fromhex("d1b1c98dd7689fb8ec11d242b123dc9b")).hex())
print("mask_server=" + mask(shp, bytes.fromhex("2cd0991cd25b0aac406a5816b6394100")).hex())
pk = bytes.fromhex("c300000001088394c8f03e5157080000449e00000002d1b1c98dd7689fb8ec11d242b123dc9b")
pr = hdrprot(pk, 18, 4, chp)
print("hp_rc=0"); print("hp_protected=" + pr[:22].hex())
print("hp_unprot_pnlen=%d" % pnlen_von(pr[0] ^ (mask(chp, pr[22:38])[0] & 0x0f)))
print("hp_unprotected=" + hdrprot(pr, 18, 4, chp, True)[:22].hex())
pk2 = bytes.fromhex("4200bff4d1b1c98dd7689fb8ec11d242b123dc9b0000")
print("hp_short=" + hdrprot(pk2, 1, 3, chp)[:4].hex())
print("hp_kurz=-1")
print("pn_rfc=%d" % decode(0xa82f30ea, 0x9b32, 2)); print("pn_erste=%d" % decode(-1, 0, 1))
print("pn_zurueck=%d" % decode(512, 250, 1)); print("pn_vor=%d" % decode(255, 3, 1))

hdr = bytes.fromhex("c30000000108") + dcid + b"\0\0" + bytes([65, 52]) + bytes([0x12, 0x34, 0x56, 0x78])
pl = bytes((i * 13 + 5) & 255 for i in range(288))
pn = 0x12345678
nonce = bytes(a ^ b for a, b in zip(civ, (b"\0" * 4) + pn.to_bytes(8, "big")))
pkt = hdr + AESGCM(ck).encrypt(nonce, pl, hdr)
pkt = hdrprot(pkt, 18, 4, chp)
print("seal_len=%d" % len(pkt)); print("seal_pkt=" + pkt.hex())
open(sys.argv[1], "wb").write(pkt)
print("open_len=288"); print("open_pn=%d" % pn); print("open_klartext_gleich=1")
print("verfaelscht_angenommen=0"); print("unversehrt_len=288"); print("falscher_schluessel=-1"); print("falsche_pn_basis=-1")
