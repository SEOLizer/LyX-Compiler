#!/usr/bin/env bash
# tests/arm64_objekt_macho_3808_test.sh — #3808:
#  (1) arm64 --emit=obj schreibt ein ET_REL; gebunden mit ld und unter qemu
#      ausgefuehrt (Literal beschreibbar, Modulvariable, fn-Zeiger, extern fn).
#  (2) macos-arm64: Literale und Modulvariablen liegen in __DATA (RW), jedes
#      ADRP+ADD zeigt dorthin. Am Erzeugnis gemessen (kein Mac).
#  (3) Ziele ohne Objektschreiber weisen --emit=obj ab.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/* 2>/dev/null; rmdir "$TMP" 2>/dev/null' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
LD="$(command -v aarch64-linux-gnu-ld || true)"; AS="$(command -v aarch64-linux-gnu-as || true)"
if [ -z "$LD" ] || [ -z "$AS" ] || [ -z "$QEMU_ARM64" ]; then echo "FAIL aarch64-ld/as oder qemu fehlt — NICHT gemessen"; exit 1; fi
bau() { ( cd "$ROOT" && "$LYXC" "$@" --std-path="$ROOT" ) >"$TMP/log" 2>&1; }

cat > "$TMP/l.lyx" <<'LYX'
import std.io;
var g: int64 := 7;
@capabilities([system.exit])
extern fn myadd(a: int64, b: int64): int64 link "x";
fn dbl(x: int64): int64 { return x * 2; }
fn main(): int64 {
  var s: pchar := "zauberwort";
  StrSetChar(s, 0, 90);
  PrintStrLn(s);
  var f: fn(int64): int64 := dbl;
  g := g + 1;
  return myadd(g, f(3));
}
LYX
printf '.text\n.global myadd\n.type myadd,%%function\nmyadd:\n add x0,x0,x1\n ret\n' > "$TMP/x.s"
"$AS" "$TMP/x.s" -o "$TMP/x.o"
if ! bau "$TMP/l.lyx" --target=arm64 --emit=obj -o "$TMP/l.o"; then nok "obj uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"
elif [ "$(od -An -tx1 -j16 -N1 "$TMP/l.o" | tr -d ' ')" != "01" ]; then nok "kein ET_REL"
elif ! "$LD" "$TMP/l.o" "$TMP/x.o" -o "$TMP/l.bin" >"$TMP/log" 2>&1; then nok "ld: $(head -1 "$TMP/log")"
else
  out="$(timeout 10 "$QEMU_ARM64" "$TMP/l.bin")"; rc=$?
  if [ "$rc" = 14 ] && [ "$out" = "Zauberwort" ]; then ok "arm64 Objekt gebunden und ausgefuehrt"; else nok "rc=$rc Ausgabe='$out' (erwartet 14, Zauberwort)"; fi
fi

sed -e '/capabilities/d' -e '/extern fn/d' -e 's/myadd(g, f(3))/g + f(3)/' "$TMP/l.lyx" > "$TMP/m.lyx"
if ! bau "$TMP/m.lyx" --target=macos-arm64 -o "$TMP/m"; then nok "macos-arm64 uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"
elif python3 -I - "$TMP/m" <<'PY'
import struct, sys
b = open(sys.argv[1], 'rb').read()
seg = {}; o = 32
for _ in range(struct.unpack_from('<I', b, 16)[0]):
    cmd, size = struct.unpack_from('<II', b, o)
    if cmd == 0x19:
        name = b[o+8:o+24].rstrip(b'\0').decode()
        va, vs, fo, fs, mx, ip = struct.unpack_from('<QQQQII', b, o+24)
        seg[name] = (va, vs, fo, fs, ip)
    o += size
tva, _, tfo, tfs, tip = seg['__TEXT']
assert '__DATA' in seg, 'kein __DATA'
dva, dvs, dfo, dfs, dip = seg['__DATA']
assert dip == 3 and tip == 5 and dfo % 0x4000 == 0 and dfo >= tfs and dfo + dfs <= len(b), seg
assert b.find(b'zauberwort\0') >= dfo, 'Literal nicht in __DATA'
data = b[dfo:dfo+dfs]
ziele = []
for i in range(0x4000, tfs - 4, 4):
    a, c = struct.unpack_from('<II', b, i)
    if a & 0x9F00001F == 0x90000009 and c & 0xFFC003FF == 0x91000129:
        s = (((a >> 5) & 0x7FFFF) << 2) | ((a >> 29) & 3)
        if s & 0x100000: s -= 0x200000
        ziele.append(((tva + i) & ~0xFFF) + (s << 12) + ((c >> 10) & 0xFFF))
assert ziele and all(dva <= z < dva + dvs for z in ziele), 'ADRP-Ziel ausserhalb __DATA: %s' % [hex(z) for z in ziele]
assert dva + data.find(b'zauberwort\0') in ziele, 'kein ADRP zeigt auf das Literal'
assert dva in ziele and struct.unpack_from('<Q', data, 0)[0] == 7, 'Modulvariable g=7 nicht in __DATA'
PY
then ok "macos-arm64: Literal und Modulvariable in __DATA"; else nok "macos-arm64 Mach-O"; fi

for z in riscv64 macos-arm64 macos-x86_64 windows-arm64 win64 wasm32; do
  if bau "$TMP/m.lyx" --target=$z --emit=obj -o "$TMP/no"; then nok "$z: --emit=obj angenommen"
  elif grep -q '#3808' "$TMP/log"; then ok "$z weist --emit=obj ab"
  else nok "$z: andere Meldung: $(grep -m1 -i error "$TMP/log")"; fi
done

# Objekt ohne main: die Laufzeit-Startwerte haengen an __lyx_modinit, die der
# Wirt ruft (ebnf.md). Ohne den Ruf fehlt die 5.
printf 'var z: int64 := 7;\nvar st: int64 := f();\nfn f(): int64 { return 5; }\npub fn lies(): int64 { var s: pchar := "A"c; return peek8(s as int64) + z + st; }\n' > "$TMP/o.lyx"
printf '.global _start\n_start:\n  bl __lyx_modinit\n  bl lies\n  mov x8, #93\n  svc #0\n' > "$TMP/s.s"
if bau "$TMP/o.lyx" --target=arm64 --emit=obj -o "$TMP/o.o" && aarch64-linux-gnu-as "$TMP/s.s" -o "$TMP/s.o" && aarch64-linux-gnu-ld "$TMP/s.o" "$TMP/o.o" -o "$TMP/o.bin"; then
  "$QEMU_ARM64" "$TMP/o.bin"; rc=$?
  [ "$rc" = 77 ] && ok "Objekt ohne main: __lyx_modinit + lies = 77" || nok "Objekt ohne main: rc $rc"
else nok "Objekt ohne main: $(grep -m1 -i error "$TMP/log")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
