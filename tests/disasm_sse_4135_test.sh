#!/usr/bin/env bash
# tests/disasm_sse_4135_test.sh -- #4135: die SSE-Tabelle von src/tools/disasm/x86.lyx nannte
# `addpd` als `addps` und kannte `movhpd` nicht. tests/disasm_test.sh vergleicht nur
# Befehlsgrenzen und sieht einen falschen Namen nicht; hier werden MNEMONIK und LAENGE je Form
# (kein Praefix/66/F2/F3 x Opcode x Register/Speicher) gegen objdump gehalten.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0 2>/dev/null

if ! command -v objdump >/dev/null 2>&1; then
  echo "SKIP: objdump fehlt -- ohne Gegenstueck misst der Vergleich nichts"
  exit 0
fi

# Je Form ein 16-Byte-Feld, mit nop aufgefuellt.
python3 - "$TMP/blob" <<'PY'
import sys
ops = [0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x28,0x29,0x2E,0x2F] + list(range(0x50,0x60)) + [0xC2,0xC6]
b = bytearray()
for pre in ([], [0x66], [0xF2], [0xF3]):
    for op in ops:
        for modrm in (0xCA, 0x0A):
            i = pre + [0x0F, op, modrm]
            if op in (0xC2, 0xC6): i.append(9)
            b += bytes(i + [0x90] * (16 - len(i)))
    # VEX 2-Byte: vmovss/vmovsd hiessen vmovuss/vmovusd
for pp in range(4):
    for op in (0x10, 0x11, 0x58):
        i = [0xC5, 0xF8 | pp, op, 0x0A]
        b += bytes(i + [0x90] * (16 - len(i)))
open(sys.argv[1], 'wb').write(b)
PY
N=$(( $(stat -c %s "$TMP/blob") / 16 ))

cat > "$TMP/s.lyx" <<'LYX'
import src.tools.disasm.x86;
fn main(): int64 {
  var buf: int64 := alloc(65536);
  var fd: int64 := open("blob"c, 0, 0);
  var n: int64 := read(fd, buf, 65536);
  var aus: DisAus := new DisAus();
  aus.Create();
  var pos: int64 := 0;
  while (pos < n) {
    aus.len := 0;
    var lg: int64 := dis_befehl(aus, buf, pos, pos + 16, pos);
    PrintInt(lg); PrintStr(" "c);
    write(1, aus.puf, aus.len);
    PrintLn(""c);
    pos := pos + 16;
  }
  return 0;
}
LYX
if ! ( ulimit -v 4000000; cd "$TMP" && timeout 600 "$LYXC" --std-path="$ROOT" s.lyx -o s ) >"$TMP/cc" 2>&1; then
  echo "FAIL Sonde uebersetzt nicht: $(grep -im3 error "$TMP/cc")"; exit 1
fi
( ulimit -v 4000000; cd "$TMP" && timeout 60 ./s ) > "$TMP/my" || { echo "FAIL Sonde bricht ab"; exit 1; }
objdump -D -z -b binary -m i386:x86-64 -M intel --no-show-raw-insn "$TMP/blob" > "$TMP/od"

python3 - "$TMP/od" "$TMP/my" "$N" <<'PY'
import re, sys
od = {}
for z in open(sys.argv[1]):
    m = re.match(r'\s*([0-9a-f]+):\t(.*)', z)
    if m: od[int(m.group(1), 16)] = m.group(2).strip()
adr = sorted(od)
my = open(sys.argv[2]).read().split('\n')
ok = fail = 0
for k in range(int(sys.argv[3])):
    a = 16 * k
    t = od.get(a, '(bad)')
    if '(bad)' in t or t.split()[0] in ('data16', 'repz', 'repnz', 'rex'):
        continue                      # keine gueltige Form
    soll_lg = adr[adr.index(a) + 1] - a
    lg, _, text = my[k].partition(' ')
    if int(lg) == soll_lg and text.split()[:1] == t.split()[:1]:
        ok += 1
    else:
        fail += 1
        print('FAIL Feld %d: objdump "%s" (%d), Lyx "%s" (%s)' % (k, t, soll_lg, text, lg))
if ok < 100:
    fail += 1
    print('FAIL nur %d Formen verglichen' % ok)
print('Ergebnis: %d PASS, %d FAIL' % (ok, fail))
sys.exit(1 if fail else 0)
PY
