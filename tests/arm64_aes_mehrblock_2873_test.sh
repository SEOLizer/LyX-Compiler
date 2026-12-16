#!/usr/bin/env bash
# tests/arm64_aes_mehrblock_2873_test.sh -- #2873, Teil 4: AES-Mehrblock auf arm64.
#   571 aes_enc2_block(dst, src, rk, rounds)   573 aes_enc4_block(dst, src, rk, rounds)
#   572 aes_dec2_block(dst, src, drk, rounds)  574 aes_dec4_block(dst, src, drk, rounds)
# Je Runde wird der Schluessel einmal geladen und auf alle Blocks angewandt
# (AESE/AESMC bzw. AESD/AESIMC). ALLE Blocks werden vor dem ersten Schreiben
# geladen, dst == src ist also erlaubt (std/crypto/aes.lyx ruft es in place).
#
# Der WERT wird gegen eine unabhaengige Erwartung gemessen: die Rundenschluessel
# rechnet dieses Skript in Python (FIPS 197, 5.2), die Blockergebnisse kommen
# aus der Python-Bibliothek `cryptography` (ECB, ohne Auffuellung) und passen zu
# FIPS-197 Anhang C. Der Entschluesselungsplan ist der aequivalente inverse
# Plan (FIPS 197, 5.3.5): drk[0] = rk[n], drk[i] = InvMixColumns(rk[n-i]),
# drk[n] = rk[0]. Ein Invariantentest waere hier blind (#1829).
#
# Erzeugnis beidseitig (#1823): AESE/AESMC bzw. AESD/AESIMC stehen mit Zusage im
# Erzeugnis, in der richtigen Zahl je Block (enc4: 8 AESE, 4 AESMC); ohne Zusage
# bricht der Aufruf laut mit rc 1 ab und enthaelt keinen AESE-Befehl. Auf riscv64
# bleibt 571 beim PANIK-Zweig (keine Mehrblock-API dort).
#
# qemu taugt, weil nur Korrektheit geprueft wird. Keine Zahl ist eine Zeitaussage.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$(dirname "$0")/lib/qemu.sh"   # #2048
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt: ohne Ausfuehrung keine Wirkung"; exit 1; fi

python3 -I - "$TMP" <<'PY'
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
PY
if [ $? -ne 0 ]; then echo "FAIL Python-Erwartung"; exit 1; fi
build() { local src=$1 n=$2; shift 2; ( timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/$src.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
pats={'aese':0x4E284800,'aesmc':0x4E286800,'aesd':0x4E285800,'aesimc':0x4E287800}
print(sum((x&0xFFFFFC00)==pats[sys.argv[2]] for x in w))" "$1" "$2"; }

if build mb hw --target=arm64 --target-cpu=+aes; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then pr ok "enc2/enc4/dec2/dec4 in place, AES-128/192/256, gegen cryptography und FIPS-197 (Zeilen: $(wc -l < "$TMP/exp.txt"))"; else pr no "Bytes weichen ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
else pr no "arm64 mit +aes uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi

if build ctr ctr --target=arm64 --target-cpu=+aes; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/ctr" > "$TMP/ctr.out" ); rc=$?
  a=$(cnt "$TMP/ctr" aese)
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/ctr.out" "$TMP/ctr_exp.txt" && [ "$a" -ge 8 ]; then pr ok "AES256CTR (77 Byte: Vierer plus Rest) gegen cryptography-CTR, Erzeugnis mit $a AESE"; else pr no "AES256CTR weicht ab (rc=$rc, AESE $a)"; diff "$TMP/ctr.out" "$TMP/ctr_exp.txt" | head -4; fi
else pr no "AES256CTR uebersetzt nicht mit +aes"; sed -n 1,3p "$TMP/ctr.log"; fi

if build enc4 enc4 --target=arm64 --target-cpu=+aes; then
  a=$(cnt "$TMP/enc4" aese); m=$(cnt "$TMP/enc4" aesmc)
  if [ "$a" -eq 8 ] && [ "$m" -eq 4 ]; then pr ok "enc4 im Erzeugnis: 8 AESE (4 Schleife, 4 letzte Runde), 4 AESMC je Block"; else pr no "enc4: AESE $a (erwartet 8), AESMC $m (erwartet 4)"; fi
else pr no "enc4 uebersetzt nicht"; fi

if build dec2 dec2 --target=arm64 --target-cpu=+aes; then
  a=$(cnt "$TMP/dec2" aesd); m=$(cnt "$TMP/dec2" aesimc)
  if [ "$a" -eq 4 ] && [ "$m" -eq 2 ]; then pr ok "dec2 im Erzeugnis: 4 AESD, 2 AESIMC"; else pr no "dec2: AESD $a (erwartet 4), AESIMC $m (erwartet 2)"; fi
else pr no "dec2 uebersetzt nicht"; fi

if build mb nozusage --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/nozusage" >/dev/null 2>&1 ); rc=$?
  a=$(cnt "$TMP/nozusage" aese); d=$(cnt "$TMP/nozusage" aesd)
  if [ "$rc" -eq 1 ] && [ "$a" -eq 0 ] && [ "$d" -eq 0 ]; then pr ok "ohne Zusage: laut rc 1, kein AESE/AESD im Erzeugnis"; else pr no "ohne Zusage: rc=$rc, AESE $a, AESD $d"; fi
else pr no "arm64 ohne Zusage uebersetzt nicht"; fi

if build mb rv --target=riscv64; then
  ( ulimit -c 0; timeout 60 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu "$TMP/rv" >/dev/null 2>&1 ); rc=$?
  if [ "$rc" -ne 0 ]; then pr ok "riscv64: 571..574 bleiben beim PANIK-Zweig (rc $rc)"; else pr no "riscv64: Aufruf lief durch (rc 0), PANIK fehlt"; fi
else pr no "riscv64 uebersetzt das Testprogramm nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
