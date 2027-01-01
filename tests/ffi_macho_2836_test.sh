#!/usr/bin/env bash
# tests/ffi_macho_2836_test.sh — #2836 (Nachfolger von ffi_ohne_import_2169):
# extern fn auf macos-arm64 am ERZEUGNIS. Beide Seiten: die Bind-Opcodes nennen
# Symbol, Bibliothek und GOT-Platz, UND jede Aufrufstelle (ADRP x9 + LDR x9 +
# BLR x9) trifft den Platz des richtigen Symbols. Ob dyld das startet, misst
# .github/workflows/macos.yml (tests/macos_runner/ffi.lyx).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { "$LYXC" --target=macos-arm64 --std-path="$ROOT" "$1" -o "$2" >"$2.log" 2>&1; }

cat > "$TMP/ffi.lyx" <<'LYX'
@cap(system.ffi)
extern fn strlen(s: pchar): int64 link "libc.so.6";
@cap(system.ffi)
extern fn snprintf(buf: int64, n: usize, fmt: pchar, ...): int32 link "libc.so.6";
@cap(system.ffi)
extern fn crc32(c: uint64, buf: pchar, len: uint32): uint64 link "libz.dylib";
fn main(): int64 {
  var b: int64 := mmap(0, 64, 3, 34, -1, 0);
  snprintf(b, 64, "%d"c, 7);
  return strlen("ab"c) + crc32(0, "x"c, 1);
}
LYX

cat > "$TMP/pruef.py" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
ncmds = struct.unpack_from('<I', d, 16)[0]; o = 32
libs = []; segs = []; info = None
for _ in range(ncmds):
    c, n = struct.unpack_from('<II', d, o)
    if c == 0xC:  libs.append(d[o + struct.unpack_from('<I', d, o+8)[0]:o+n].split(b'\0')[0].decode())
    if c == 0x19: segs.append((d[o+8:o+24].rstrip(b'\0').decode(), *struct.unpack_from('<QQQQ', d, o+24)))
    if c == 0x80000022: info = struct.unpack_from('<IIIII', d, o+8)
    o += n
assert libs == ['/usr/lib/libSystem.B.dylib', '/usr/lib/libz.dylib'], libs
assert info, 'LC_DYLD_INFO_ONLY fehlt'
p, end = info[2], info[2] + info[3]
got = {}; ordn = 0; name = ''; addr = 0
def uleb():
    global p
    v = s = 0
    while True:
        b = d[p]; p += 1; v |= (b & 127) << s; s += 7
        if b < 128: return v
while p < end:
    op = d[p] & 0xF0; imm = d[p] & 0x0F; p += 1
    if op == 0x10: ordn = imm
    elif op == 0x40: e = d.index(b'\0', p); name = d[p:e].decode(); p = e + 1
    elif op == 0x50: assert imm == 1
    elif op == 0x70: addr = segs[imm][1] + uleb()
    elif op == 0x90: got[addr] = (name, ordn); addr += 8
    elif op == 0: break
    else: raise AssertionError('Opcode %#x' % op)
assert sorted(got.values()) == [('_crc32', 2), ('_snprintf', 1), ('_strlen', 1)], got
data = [s for s in segs if s[0] == '__DATA'][0]
assert all(data[1] <= a < data[1] + data[2] for a in got), 'GOT ausserhalb __DATA'
# Aufrufstellen: ADRP x9 / LDR x9,[x9,#off] / BLR x9
text = [s for s in segs if s[0] == '__TEXT'][0]
w = lambda at: struct.unpack_from('<I', d, at)[0]
calls = []; snprintf_at = None
for at in range(text[3] + 0x4000, text[3] + text[4] - 8, 4):
    a, l, b = w(at), w(at+4), w(at+8)
    if a & 0x9F00001F == 0x90000009 and l & 0xFFC003FF == 0xF9400129 and b == 0xD63F0120:
        imm = ((a >> 5) & 0x7FFFF) << 2 | (a >> 29) & 3
        if imm >= 1 << 20: imm -= 1 << 21
        pc = text[1] + at
        ziel = ((pc >> 12) + imm << 12) + ((l >> 10) & 0xFFF) * 8
        calls.append(got[ziel][0])
        if got[ziel][0] == '_snprintf': snprintf_at = at
assert sorted(calls) == ['_crc32', '_snprintf', '_strlen'], calls
# variadisch: das einzige variable Argument liegt auf dem Stapel (STR x9,[sp])
vor = [w(a) for a in range(snprintf_at - 48, snprintf_at, 4)]
assert 0xF90003E9 in vor, 'variadisches Argument nicht auf dem Stapel'
PY

if bau "$TMP/ffi.lyx" "$TMP/f" && python3 -I "$TMP/pruef.py" "$TMP/f" 2>"$TMP/py"; then
  ok "Bindungen, Bibliotheken, Aufrufstellen, variadische Stapelregel"
else nok "$(grep -m1 -i error "$TMP/f.log") $(tail -1 "$TMP/py" 2>/dev/null)"; fi

printf 'fn main(): int64 { return 7; }\n' > "$TMP/ohne.lyx"
if bau "$TMP/ohne.lyx" "$TMP/o" && ! python3 -I -c 'import sys,struct; d=open(sys.argv[1],"rb").read(); sys.exit(0 if struct.pack("<II",0x80000022,48) in d else 1)' "$TMP/o"; then
  ok "ohne extern fn: keine Bindungen"
else nok "ohne extern fn"; fi

abweisen() { # name, deklaration, aufruf, meldung
  printf '@cap(system.ffi)\n%s\nfn main(): int64 { return %s; }\n' "$2" "$3" > "$TMP/x.lyx"
  if ! bau "$TMP/x.lyx" "$TMP/x" && grep -q "$4" "$TMP/x.log"; then ok "$1"
  else nok "$1: $(grep -m1 -iE 'error' "$TMP/x.log")"; fi
}
abweisen "Linux-Bibliothek ohne Entsprechung" 'extern fn zlibVersion(): int64 link "libz.so.1";' 'zlibVersion()' "hat keine macOS-Entsprechung"
abweisen "schmaler Parameter ab dem neunten" \
  'extern fn f(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, h: int64, i: int32): int64 link "libc.so.6";' \
  'f(1,2,3,4,5,6,7,8,9)' "schmaler als 8 Byte"

if ! "$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/ffi.lyx" -o "$TMP/x64" >"$TMP/x64.log" 2>&1 && grep -q "nur macos-arm64" "$TMP/x64.log" && [ ! -e "$TMP/x64" ]; then ok "macosx64: extern fn laut abgewiesen"
else nok "macosx64: extern fn nicht abgewiesen"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
