#!/usr/bin/env bash
# #3481 — android-arm64 OHNE --shared: Bionic verlangt eine Sektionstabelle
# (e_shentsize 64), ein dynamisch gebundenes Programm zusaetzlich ET_DYN und
# PT_PHDR. Gemessen am Erzeugnis; das statische Programm laeuft unter qemu.
# Die Wirkung am Bionic-Lader misst tools/android_avd_nachweis.sh (AVD).
set -u
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
no()  { echo "FAIL $1"; FAIL=$((FAIL+1)); }
command -v python3 >/dev/null || { echo "FAIL python3 fehlt"; exit 1; }

cat > "$TMP/s.lyx" <<'LYX'
import std.io;
var g: int64 := 40;
fn main(): int64 { g := g + 2; PrintLn("HalloVonLyx"); return g; }
LYX
cat > "$TMP/d.lyx" <<'LYX'
import std.io;
@capabilities([system.tty])
extern fn __android_log_write(prio: int64, tag: pchar, text: pchar): int64 link "liblog.so";
var g: int64 := 40;
fn main(): int64 { __android_log_write(4, "lyx"c, "x"c); g := g + 2; PrintLn("HalloVonLyx"); return g; }
LYX

pruefe() {  # datei, erwarteter e_type, dynamisch(0/1)
  python3 -I - "$1" "$2" "$3" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
etype = struct.unpack_from('<H', d, 16)[0]
phoff, shoff = struct.unpack_from('<QQ', d, 32)
phnum = struct.unpack_from('<H', d, 56)[0]
shentsize, shnum, shstrndx = struct.unpack_from('<HHH', d, 58)
ph = [struct.unpack_from('<IIQQQQQQ', d, phoff + 56 * i) for i in range(phnum)]
def bad(m): sys.exit(m)
if etype != int(sys.argv[2]): bad("e_type %d" % etype)
if shentsize != 64 or shnum < 2 or not 0 < shstrndx < shnum: bad("Sektionskopf %d %d %d" % (shentsize, shnum, shstrndx))
if shoff + 64 * shnum > len(d): bad("Tabelle hinter Dateiende")
sh = [struct.unpack_from('<IIQQQQIIQQ', d, shoff + 64 * i) for i in range(shnum)]
if sh[shstrndx][1] != 3: bad("shstrndx zeigt nicht auf STRTAB")
tab = d[sh[shstrndx][4]:][:sh[shstrndx][5]]
names = [tab[s[0]:tab.index(b'\0', s[0])].decode() for s in sh]
if '.text' not in names or '.data' not in names: bad("Namen %s" % names)
for p in ph:  # W^X und Seitenlage
    if p[0] == 1 and p[1] & 3 == 3: bad("RWX-Segment")
    if p[0] == 1 and p[2] % 0x10000 != p[3] % 0x10000: bad("Ausrichtung")
if sys.argv[3] == '1':
    if ph[0][0] != 6 or ph[0][2] != phoff or ph[0][5] != 56 * phnum: bad("PT_PHDR fehlt/falsch")
    dp = [p for p in ph if p[0] == 2][0]
    ds = [s for s in sh if s[1] == 6]
    if len(ds) != 1 or ds[0][4] != dp[2] or ds[0][5] != dp[5]: bad("SHT_DYNAMIC != PT_DYNAMIC")
    if sh[ds[0][6]][1] != 3: bad("sh_link ohne STRTAB")
    ip = [p for p in ph if p[0] == 3][0]
    if d[ip[2]:ip[2] + ip[5]] != b'/system/bin/linker64\0': bad("PT_INTERP")
PY
}

for f in s d; do
  "$LYXC" --std-path="$ROOT" --target=android-arm64 "$TMP/$f.lyx" -o "$TMP/$f" >"$TMP/$f.log" 2>&1 || no "$f uebersetzt: $(grep -m1 -i error "$TMP/$f.log")"
done
if m="$(pruefe "$TMP/s" 2 0 2>&1)"; then ok "statisch: ET_EXEC mit Sektionstabelle"; else no "statisch: $m"; fi
if m="$(pruefe "$TMP/d" 3 1 2>&1)"; then ok "dynamisch: ET_DYN, PT_PHDR, SHT_DYNAMIC"; else no "dynamisch: $m"; fi
if [ -z "$QEMU_ARM64" ]; then no "arm64-Emulator fehlt: Wirkung nicht gemessen"
else
  aus="$(timeout 30 "$QEMU_ARM64" "$TMP/s")"; rc=$?
  if [ "$rc" = 42 ] && [ "$aus" = HalloVonLyx ]; then ok "statisch laeuft: PC-relative Modulvariable = 42"; else no "statisch: rc=$rc aus=$aus"; fi
fi
# Gegenseite: linux-arm64 bleibt ohne Tabelle und ET_EXEC.
"$LYXC" --std-path="$ROOT" --target=linux-arm64 "$TMP/s.lyx" -o "$TMP/l" >/dev/null 2>&1
if [ "$(od -An -tu2 -j58 -N4 "$TMP/l" | tr -s ' ')" = " 0 0" ]; then ok "linux-arm64 unveraendert ohne Sektionstabelle"; else no "linux-arm64 traegt Sektionskoepfe"; fi

echo "ERGEBNIS: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
