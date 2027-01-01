#!/usr/bin/env bash
# #4020: (1) macos-arm64 traegt Dylinker, libSystem, __LINKEDIT und eine
# Ad-hoc-Signatur, deren Seitenhashes hier unabhaengig nachgerechnet werden.
# Ob macOS das Erzeugnis startet, ist damit NICHT belegt (kein Mac).
# (2) `@cpu` einer importierten Unit wird auf arm64/riscv64 gemeldet.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { "$LYXC" "$@" -I "$TMP" --std-path="$ROOT" >"$TMP/log" 2>&1; }

cat > "$TMP/pruef.py" <<'PY'
import struct, sys, hashlib
b = open(sys.argv[1], 'rb').read()
ncmds, sizecmds, flags = struct.unpack_from('<III', b, 16)
o = 32; cmds = {}; seg = {}
for _ in range(ncmds):
    c, n = struct.unpack_from('<II', b, o)
    assert n % 8 == 0 and n >= 8, (hex(c), n)
    cmds.setdefault(c, []).append(o)
    if c == 0x19:
        seg[b[o+8:o+24].rstrip(b'\0').decode()] = struct.unpack_from('<QQQQ', b, o+24)
    o += n
assert o == 32 + sizecmds, 'sizeofcmds'
assert flags & 0x4, 'MH_DYLDLINK fehlt'
def name(c):
    at = cmds[c][0]; off = struct.unpack_from('<I', b, at+8)[0]
    return b[at+off:].split(b'\0')[0]
assert name(0xE) == b'/usr/lib/dyld'
assert name(0xC) == b'/usr/lib/libSystem.B.dylib'
assert 0x32 in cmds and 2 in cmds and 0xB in cmds and 0x80000028 in cmds
va, vs, fo, fs = seg['__LINKEDIT']
# #4045: LC_UUID aus dem Inhalt ab der ersten Seite bis __LINKEDIT
code_at = struct.unpack_from('<Q', b, cmds[0x80000028][0]+8)[0]   # LC_MAIN entryoff
u = bytearray(hashlib.sha256(b[code_at:fo]).digest()[:16]); u[6] = u[6] & 15 | 0x80; u[8] = u[8] & 63 | 0x80
assert len(cmds.get(0x1B, [])) == 1 and b[cmds[0x1B][0]+8:cmds[0x1B][0]+24] == bytes(u), 'LC_UUID'
seite = 0x1000 if struct.unpack_from('<I', b, 4)[0] == 0x01000007 else 0x4000
assert fo % seite == 0 and fo + fs == len(b) and vs % seite == 0, 'LINKEDIT'
for n, s in seg.items():
    if n not in ('__LINKEDIT', '__PAGEZERO'):
        assert s[2] + s[3] <= fo and s[0] + s[1] <= va, n + ' ueberlappt LINKEDIT'
if 0x1D not in cmds:               # macos-x86_64: keine Signaturpflicht
    assert struct.unpack_from('<I', b, 4)[0] == 0x01000007, 'arm64 ohne Signatur'
    sys.exit(0)
off, size = struct.unpack_from('<II', b, cmds[0x1D][0]+8)
assert off % 16 == 0 and off >= fo and off + size == len(b), 'Signatur nicht am Ende'
magic, length, count, slot, sat = struct.unpack_from('>IIIII', b, off)
assert magic == 0xFADE0CC0 and length == size and count == 1 and slot == 0
cd = off + sat
m, clen, ver, fl, hoff, ioff, nsp, ncode, limit = struct.unpack_from('>IIIIIIIII', b, cd)
hsize, htype, _, page = struct.unpack_from('>BBBB', b, cd+36)
assert m == 0xFADE0C02 and ver == 0x20400 and fl & 2 and nsp == 0
assert clen == size - sat and limit == off and (hsize, htype, page) == (32, 2, 12)
assert ncode == (limit + 4095) // 4096 and hoff + 32*ncode == clen
tb, tl, tf = struct.unpack_from('>QQQ', b, cd+64)
assert (tb, tl, tf) == (seg['__TEXT'][2], seg['__TEXT'][3], 1), 'execSeg'
assert b[cd+ioff:].split(b'\0')[0] == b'lyx'
def stimmt(d):
    return all(d[cd+hoff+32*i:cd+hoff+32*i+32] == hashlib.sha256(d[i*4096:min(limit, (i+1)*4096)]).digest()
               for i in range(ncode))
assert stimmt(b), 'Seitenhash falsch'
k = bytearray(b); k[0x4000] ^= 1
assert not stimmt(bytes(k)), 'Gegenprobe: gekipptes Byte faellt nicht auf'
PY
pruef() { # name quelltext
  printf '%b' "$2" > "$TMP/m.lyx"
  if ! bau "$TMP/m.lyx" --target=${3:-macos-arm64} -o "$TMP/m"; then nok "$1: $(grep -m1 -i error "$TMP/log")"
  elif python3 -I "$TMP/pruef.py" "$TMP/m" 2>"$TMP/py"; then ok "$1: Ladekommandos und Signatur"
  else nok "$1: $(tail -1 "$TMP/py")"; fi
}
pruef "ohne Daten" 'fn main(): int64 { return 7; }\n'
cp "$TMP/m" "$TMP/m1"; pruef "zweiter Bau" 'fn main(): int64 { return 7; }\n'
cmp -s "$TMP/m" "$TMP/m1" && ok "LC_UUID: zwei Baeue byte-gleich" || nok "LC_UUID: Bau nicht reproduzierbar"
pruef "mit __DATA" 'var g: int64 := 7;\nfn main(): int64 { g := g + 1; return g; }\n'

pruef "x86-64 ohne Daten" 'fn main(): int64 { return 7; }\n' macos-x86_64
pruef "x86-64 mit Daten" 'var g: int64 := 7;\nfn main(): int64 { PrintStr("x"c); g := g + 1; return g; }\n' macos-x86_64

printf 'unit cz;\n@cpu(+zbb);\npub fn hat(): int64 { if (TARGET_HAS_ZBB) { return 1; } return 0; }\n' > "$TMP/cz.lyx"
printf 'import cz;\nfn main(): int64 { return hat(); }\n' > "$TMP/c.lyx"
if bau "$TMP/c.lyx" --target=riscv64 -o "$TMP/c" && grep -q "#4020" "$TMP/log"; then ok "riscv64: @cpu der Unit wird gemeldet"
else nok "riscv64: keine Meldung"; fi
if bau "$TMP/c.lyx" --target=riscv64 --target-cpu=+zbb -o "$TMP/c" && ! grep -q "#4020" "$TMP/log"; then ok "mit --target-cpu=+zbb keine Meldung"
else nok "Meldung trotz Zusage"; fi
# dieselbe Unit als .lyu: TARGET_HAS_ZBB darf nicht als 1 eingefroren sein
mkdir "$TMP/lyu"; cp "$TMP/c.lyx" "$TMP/lyu/c.lyx"
"$LYXC" "$TMP/cz.lyx" --std-path="$ROOT" --target=riscv64 --compile-unit --with-objcode -o "$TMP/lyu/cz.lyu" >"$TMP/log" 2>&1
if grep -q "#4020" "$TMP/log" && "$LYXC" "$TMP/lyu/c.lyx" -I "$TMP/lyu" --std-path="$ROOT" --target=riscv64 -o "$TMP/lyu/c" >"$TMP/log" 2>&1 \
   && [ -n "${QEMU_RISCV64:-}" ]; then
  "$QEMU_RISCV64" "$TMP/lyu/c"; rc=$?
  [ "$rc" = 0 ] && ok ".lyu: TARGET_HAS_ZBB bleibt 0, Meldung beim Vorkompilieren" || nok ".lyu: rc=$rc statt 0"
else nok ".lyu: $(head -3 "$TMP/log")"; fi
if bau "$TMP/c.lyx" -o "$TMP/c" && ! grep -q "#4020" "$TMP/log"; then ok "x86-64: keine Meldung"
else nok "x86-64 meldet"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
