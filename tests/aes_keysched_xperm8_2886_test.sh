#!/bin/bash
# #2886 (a, Schluesselexpansion): _aesKeySubWord ueber XPERM8 hinter +zbkx.
#
# Gemessen wird der WERT: die expandierten Schluessel von AES128/192/256KeyExpand
# gegen eine FIPS-197-Referenz in Python (eigene Rechnung, Sbox aus dem GF(2^8)-
# Inversen erzeugt, nicht aus dem Lyx-Code). Keys: die FIPS-197-Anhangsschluessel
# (00..0f / 00..17 / 00..1f) plus je 6 Zufallsschluessel (fester Seed).
# Gepruefte Wege: riscv64 +zbkx (XPERM8-Pfad), riscv64 ohne Zusage (Tabellenpfad),
# x86-64 (Referenzweg).
# Zusaetzlich am Erzeugnis: die Befehlszahl xperm8 mit und ohne Zusage.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
if ! command -v python3 >/dev/null 2>&1; then echo "SKIP: kein python3"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

python3 -I - "$T" <<'PY'
import sys, os, random
T = sys.argv[1]
def gmul(a, b):
    r = 0
    while b:
        if b & 1: r ^= a
        a = ((a << 1) ^ 0x11B) if a & 0x80 else a << 1
        b >>= 1
    return r & 0xFF
def sbox():
    inv = [0] * 256
    for x in range(1, 256):
        for y in range(1, 256):
            if gmul(x, y) == 1: inv[x] = y; break
    S = []
    for x in range(256):
        b = inv[x]; s = b
        for k in range(1, 5):
            s ^= ((b << k) | (b >> (8 - k))) & 0xFF
        S.append(s ^ 0x63)
    return S
S = sbox()
def expand(key):
    nk = len(key) // 4; nr = nk + 6
    w = [list(key[4*i:4*i+4]) for i in range(nk)]
    rcon = 1
    for i in range(nk, 4 * (nr + 1)):
        t = list(w[i-1])
        if i % nk == 0:
            t = t[1:] + t[:1]
            t = [S[b] for b in t]
            t[0] ^= rcon
            rcon = gmul(rcon, 2)
        elif nk > 6 and i % nk == 4:
            t = [S[b] for b in t]
        w.append([w[i-nk][j] ^ t[j] for j in range(4)])
    return bytes(b for word in w for b in word)
rnd = random.Random(2886)
keys = {128: [], 192: [], 256: []}
keys[128].append(bytes(range(16))); keys[192].append(bytes(range(24))); keys[256].append(bytes(range(32)))
for n in (16, 24, 32):
    for _ in range(6):
        keys[n*8].append(bytes(rnd.randrange(256) for _ in range(n)))
# Lyx-Programm: je Schluessel ein Aufruf, Ausgabe des expandierten Schluessels als Hex
body = []
ref = []
for bits, fn, nbytes in ((128, "AES128KeyExpand", 176), (192, "AES192KeyExpand", 208), (256, "AES256KeyExpand", 240)):
    for k in keys[bits]:
        fill = "".join("StrSetChar(k, %d, %d); " % (i, b) for i, b in enumerate(k))
        body.append("  { var k: pchar := alloc(32) as pchar; var ek: pchar := alloc(256) as pchar; %s %s(k, ek); HexAus(ek, %d); }" % (fill, fn, nbytes))
        ref.append(expand(k).hex())
src = """import std.crypto.aes;
import std.io;
fn HexAus(p: pchar, n: int64): void {
  var d: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) { var b: int64 := StrCharAt(p, i) & 255; PrintChar(StrCharAt(d, b >> 4)); PrintChar(StrCharAt(d, b & 15)); i := i + 1; }
  PrintStr("\\n");
}
fn main(): int64 {
""" + "\n".join(body) + "\n  return 0;\n}\n"
open(os.path.join(T, "ks.lyx"), "w").write(src)
open(os.path.join(T, "ks.exp"), "w").write("\n".join(ref) + "\n")
PY
[ -s "$T/ks.exp" ] || { echo "FAIL Erwartung nicht erzeugt"; exit 1; }
N=$(wc -l < "$T/ks.exp")

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbkx "$T/ks.lyx" -o "$T/ks.zk" > "$T/l.log" 2>&1 || { echo "FAIL +zbkx uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/ks.lyx" -o "$T/ks.base" > "$T/l.log" 2>&1 || { echo "FAIL rv64 uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" "$T/ks.lyx" -o "$T/ks.x86" > "$T/l.log" 2>&1 || { echo "FAIL x86 uebersetzt nicht"; exit 1; }

exp=$(cat "$T/ks.exp")
got_zk=$( ( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64,zbkx=true "$T/ks.zk" 2>/dev/null ) )
[ "$got_zk" = "$exp" ] && pr ok "riscv64 +zbkx (XPERM8-Pfad): $N expandierte Schluessel (128/192/256) == FIPS-197-Referenz" || pr no "riscv64 +zbkx: Schluessel weichen ab"
got_b=$( ( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64 "$T/ks.base" 2>/dev/null ) )
[ "$got_b" = "$exp" ] && pr ok "riscv64 ohne Zusage (Tabellenpfad): $N Schluessel == FIPS-197-Referenz" || pr no "riscv64 ohne Zusage: Schluessel weichen ab"
got_x=$( ( ulimit -c 0; timeout 300 "$T/ks.x86" 2>/dev/null ) )
[ "$got_x" = "$exp" ] && pr ok "x86-64: $N Schluessel == FIPS-197-Referenz" || pr no "x86-64: Schluessel weichen ab"

# Befehlszahl xperm8 (Wort 0x28004033, Maske ohne rd/rs1/rs2) am Erzeugnis
cnt() { python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
w = [int.from_bytes(d[i:i+4], "little") for i in range(0x1000, len(d) - 3, 4)]
print(sum(1 for x in w if (x & 0xFE00707F) == 0x28004033))' "$1"; }
nz=$(cnt "$T/ks.zk"); nb=$(cnt "$T/ks.base")
[ "$nz" -ge 1 ] && [ "$nb" = 0 ] && pr ok "xperm8 im Erzeugnis: mit +zbkx $nz, ohne $nb" || pr no "xperm8: mit $nz, ohne $nb"

# Erzeugnis-Beleg (Ladebefehle der Schluesselexpansion): im qemu-Uebersetzungslog
# des +zbkx-Laufs (-d in_asm) gilt
#  (a) genau eine statische XPERM8-Stelle (der Nachschlag, nicht je Byte);
#  (b) kein Ladebefehl, dessen Basisregister unmittelbar aus dem XPERM8-Ergebnis
#      (rd = a0) gesetzt wird. Methode: Vorgaenger-Schreiber der Basis im selben
#      Block, bis 3 Befehle zurueck. Grenze: Datenfluss ueber Rahmenslots wird
#      NICHT verfolgt; die Adressen der Tabellenzugriffe sind darum zusaetzlich
#      von Hand gegengelesen (Tabelle + Schleifenzaehler, siehe Befund im Bericht).
( ulimit -c 0; timeout 300 "$QEMU_RISCV64" -cpu rv64,zbkx=true -d in_asm -D "$T/ks.log" "$T/ks.zk" >/dev/null 2>&1 )
befund=$(python3 -I - "$T/ks.log" <<'PY2'
import sys, re
lines = [l.split() for l in open(sys.argv[1], errors="replace") if re.match(r"^0x[0-9a-f]+:\s+[0-9a-f]{8}\s", l)]
xp = [i for i, p in enumerate(lines) if len(p) > 2 and p[2] == "xperm8"]
bad = 0
for i in xp:
    for q in lines[i+1:i+4]:
        if len(q) > 3 and q[2] in ("ld", "lw", "lh", "lb", "lbu", "lhu", "lwu"):
            base = q[-1][q[-1].find("(")+1:q[-1].find(")")] if "(" in q[-1] else ""
            if base == "a0": bad += 1
print(len(xp), bad)
PY2
)
read -r nxp nbad <<< "$befund"
[ "$nxp" = 1 ] && [ "$nbad" = 0 ] && pr ok "Schluesselexpansion: 1 statische XPERM8-Stelle, 0 Ladebefehle mit Basis = XPERM8-Ergebnis (Log)" || pr no "Schluesselexpansion: xperm8-Stellen $nxp, Ladebefehle auf Ergebnis $nbad"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AES-Schluesselexpansion ueber XPERM8 (#2886 a)"
