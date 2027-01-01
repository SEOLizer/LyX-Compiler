#!/usr/bin/env bash
# tests/win_lauf_ci_4192_test.sh -- Byte-Muster zu den Fehlern, die erst der Lauf
# auf echtem Windows gezeigt hat (#4192; ausgefuehrt: .github/workflows/windows.yml).
#   * OS-/Subsystem-Version 10.0: der arm64-Lader weist ab (0xC000007B)
#   * `mov x19/x20, x16` statt x1 in den Helfern; PrintInt-Puffer ueber x30;
#     PrintInt(0) leer
#   * _start rief die erste Funktion statt main
#   * Builtin-Argumente aus den festen Slots statt ab argBase (StrConcat)
# Dazu (#3324): das Muster, an dem tests/win_ci/canary.ps1 den Rueckfall findet.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
for p in ausgabe modul; do
  "$LYXC" --std-path="$ROOT" --target=windows-arm64 tests/win_ci/$p.lyx -o "$TMP/$p.exe" >"$TMP/$p.log" 2>&1 || { echo "FAIL $p.lyx uebersetzt nicht"; tail -3 "$TMP/$p.log"; exit 1; }
done
"$LYXC" --std-path="$ROOT" --target=win64 tests/win_ci/canary.lyx -o "$TMP/canary.exe" >"$TMP/c.log" 2>&1 || { echo "FAIL canary.lyx uebersetzt nicht"; exit 1; }
python3 -I - "$TMP" <<'PY'
import struct, sys
T = sys.argv[1]; fehler = 0
def pruefe(name, ok):
    global fehler
    print(("PASS " if ok else "FAIL ") + name); fehler += not ok
def lies(n):
    d = open(T + "/" + n, "rb").read(); pe = struct.unpack_from("<I", d, 0x3c)[0]
    o = pe + 24; sec = o + struct.unpack_from("<H", d, pe + 20)[0]
    vs, va, rs, rp = struct.unpack_from("<IIII", d, sec + 8)
    return d, o, d[rp:rp + vs]
for n in ("ausgabe.exe", "modul.exe"):
    d, o, t = lies(n)
    w = list(struct.unpack("<%dI" % (len(t) // 4), t[:len(t) // 4 * 4]))
    pruefe(n + ": OS- und Subsystem-Version 6.2", struct.unpack_from("<HH", d, o + 40) == (6, 2) and struct.unpack_from("<HH", d, o + 48) == (6, 2))
    pruefe(n + ": kein mov x19/x20, x16 in den Helfern", 0xAA1003F3 not in w and 0xAA1003F4 not in w)
    pruefe(n + ": PrintInt-Puffer endet bei sp+79", 0x91013FF4 in w and 0x91013FF5 in w)
    pruefe(n + ": PrintInt(0) zaehlt seine Ziffer", any(w[i] == 0x39000296 and w[i + 1] == 0x14000011 for i in range(len(w) - 1)))
d, o, t = lies("modul.exe")
bl = struct.unpack_from("<I", t, 8)[0]
ziel = 8 + (bl & 0x3FFFFFF) * 4
# main ist die DRITTE Funktion von modul.lyx: der Ruf geht nicht auf Offset 28,
# und am Ziel steht ein Prolog (stp x29,x30,[sp,#-16]!).
pruefe("modul.exe: _start ruft main, nicht die erste Funktion", bl >> 26 == 0x25 and ziel > 28 and struct.unpack_from("<I", t, ziel)[0] == 0xA9BF7BFD)
d, o, t = lies("ausgabe.exe")
w = list(struct.unpack("<%dI" % (len(t) // 4), t[:len(t) // 4 * 4]))
# wab_strconcat an seinem Prolog finden (80-Byte-Rahmen, x19..x23, dann x20 := x1,
# x2 := x19), dann die Rufstelle: ldur x0; ldur x1; bl dorthin.
helfer = [i for i in range(len(w) - 6) if w[i] == 0xA9BB53F3 and w[i + 5] == 0xAA1303E2]
ok = False
for h in helfer:
    for i in range(2, h):
        if w[i] >> 26 == 0x25 and i + (w[i] & 0x3FFFFFF) - (0x4000000 if w[i] & 0x2000000 else 0) == h:
            geladen = [(w[i - 2] >> 12) & 0x1FF, (w[i - 1] >> 12) & 0x1FF]
            # nicht die festen Slots -8/-16, sondern juengst beschriebene:
            # `stur x0,[x29,#..]` (der _nichtNull-Umweg schreibt dazwischen)
            stur = [(x >> 12) & 0x1FF for x in w[:i - 2] if x & 0xFFE00FFF == 0xF80003A0]
            ok = geladen != [0x1F8, 0x1F0] and set(geladen) <= set(stur[-4:])
pruefe("ausgabe.exe: StrConcat liest die Slots, in die seine Argumente geschrieben wurden", ok)
d = open(T + "/canary.exe", "rb").read()
muster = bytes.fromhex("0FBAE11E7306480FC7F0720C0F3148C1E2204809D04831E0488905")
pruefe("canary.exe: RDRAND/RDTSC-Rumpf genau einmal (Muster von canary.ps1)", d.count(muster) == 1)
print("Ergebnis: %d FAIL" % fehler)
sys.exit(1 if fehler else 0)
PY
