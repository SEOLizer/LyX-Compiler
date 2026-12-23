#!/usr/bin/env bash
# tests/arm64_literal_3792_test.sh — #3792: arm64-Literale liegen auch mit
# --emit=obj und unter windows-arm64 im beschreibbaren Datenbereich (nicht inline
# im R-X-Code). Linux-arm64 wird ausgefuehrt, das PE (ohne Lauefer) am Erzeugnis
# gemessen: das ADRP+ADD-Paar muss auf die Zeichenkette in einer schreibbaren
# Sektion zeigen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
FAIL=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
cat > "$T/l.lyx" <<'EOL'
var g: int64 := 7;
fn main(): int64 {
  var s: pchar := "zauberwort";
  StrSetChar(s, 0, 90);
  PrintStrLn(s);
  return g;
}
EOL
sed -i '1i import std.io;' "$T/l.lyx"
"$LYXC" "$T/l.lyx" --target=arm64 --emit=obj --std-path="$ROOT" -o "$T/obj" >"$T/log" 2>&1 || { echo "FAIL emit=obj: Uebersetzung"; exit 1; }
. "$ROOT/tests/lib/qemu.sh"
# #3808: --emit=obj ist ein ET_REL, erst gebunden lauffaehig.
if [ -n "$QEMU_ARM64" ] && command -v aarch64-linux-gnu-ld >/dev/null; then
  aarch64-linux-gnu-ld "$T/obj" -o "$T/bin" || { echo "FAIL emit=obj: ld"; exit 1; }
  out=$("$QEMU_ARM64" "$T/bin"); rc=$?
  if [ "$rc" = 7 ] && [ "$out" = "Zauberwort" ]; then echo "PASS emit=obj: Literal beschreibbar"
  else echo "FAIL emit=obj: rc=$rc Ausgabe=$out"; FAIL=1; fi
else echo "SKIP emit=obj: qemu oder aarch64-ld fehlt"; fi
"$LYXC" "$T/l.lyx" --target=windows-arm64 --std-path="$ROOT" -o "$T/w.exe" >"$T/log" 2>&1 || { echo "FAIL windows-arm64: Uebersetzung"; cat "$T/log"; exit 1; }
python3 -I - "$T/w.exe" <<'EOP' || FAIL=1
import struct,sys
b=open(sys.argv[1],'rb').read()
pe=struct.unpack_from('<I',b,0x3c)[0]
n=struct.unpack_from('<H',b,pe+6)[0]; opt=struct.unpack_from('<H',b,pe+20)[0]
secs=[]
for i in range(n):
    o=pe+24+opt+40*i
    vs,va,rs,ro=struct.unpack_from('<IIII',b,o+8)
    secs.append((b[o:o+8].rstrip(b'\0').decode(),vs,va,rs,ro,struct.unpack_from('<I',b,o+36)[0]))
orte=[]
for name,vs,va,rs,ro,fl in secs:
    i=b[ro:ro+vs].find(b'zauberwort\0')
    if i>=0: orte.append((name,va+i,fl))
ok=len(orte)==1 and orte[0][2]&0x80000000 and not orte[0][2]&0x20000000
ziele=set()
for name,vs,va,rs,ro,fl in secs:
    if name!='.text': continue
    for i in range(0,vs-4,4):
        a,c=struct.unpack_from('<II',b,ro+i)
        if a&0x9F00001F==0x90000009 and c&0xFFC003FF==0x91000129:
            s=(((a>>5)&0x7FFFF)<<2)|((a>>29)&3)
            if s&0x100000: s-=0x200000
            ziele.add(((va+i)&~0xFFF)+(s<<12)+((c>>10)&0xFFF))
if ok and orte[0][1] in ziele: print('PASS windows-arm64: Literal in',orte[0][0],'und ADRP+ADD zeigt darauf')
else: print('FAIL windows-arm64:',orte,sorted(map(hex,ziele))); sys.exit(1)
EOP
exit $FAIL
