#!/usr/bin/env bash
# tests/win_arm64_iat_nach_import_2606_test.sh — #2606: windows-arm64, Helferaufrufe
# bei einem Programm MIT `extern fn`-Importen.
#
# Ursache: Build() patchte die ADRP+LDR der Helfer (GetStdHandle, WriteFile,
# VirtualAlloc ...), BEVOR SetUserFfi die Importe des Programms anmeldete. Der
# IAT-Anfang ist INT + Thunkzahl*8 -- mit jedem Import rutscht er um 8 Byte. Die
# Helfer zielten so je Import einen Platz zu weit VOR die IAT. Kein Programm ohne
# eigenen Import war betroffen, deshalb fiel es erst auf, als die stdlib selbst
# Win32-Importe trug (std.time -> SleepEx).
# Gemessen wird am ERZEUGNIS: jedes `adrp x9; ldr x9,[x9,#]` muss einen benannten
# IAT-Platz treffen, und die Helfer-APIs (GetStdHandle) muessen darunter sein --
# ein Test, der nur "keine ungueltigen Ziele" prueft, waere auch von einem
# Programm ohne jeden Aufruf erfuellt.
set -uo pipefail
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
printf 'import std.time;\nimport std.io;\nfn main(): int64 { PrintLn("x"); return Sleep(1); }\n' > "$TMP/p.lyx"
if ! "$LYXC" "$TMP/p.lyx" --std-path=. --target=windows-arm64 -o "$TMP/p.exe" >"$TMP/b.log" 2>&1; then
  bad "Bau windows-arm64 mit std.time: $(head -c 200 "$TMP/b.log")"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
AUS=$(python3 -I - "$TMP/p.exe" <<'PY'
import sys, struct
d = open(sys.argv[1], 'rb').read()
pe = struct.unpack_from('<I', d, 0x3c)[0]
nsec = struct.unpack_from('<H', d, pe + 6)[0]; optsz = struct.unpack_from('<H', d, pe + 20)[0]
base = struct.unpack_from('<Q', d, pe + 48)[0]
sec = {}
for i in range(nsec):
    o = pe + 24 + optsz + i * 40
    sec[d[o:o+8].rstrip(b'\0').decode()] = struct.unpack_from('<IIII', d, o + 8)
tvs, trva, traw, tptr = sec['.text']; txt = d[tptr:tptr+traw]
r = sec['.rdata']
fo = lambda rva: r[3] + rva - r[1]
iatrva, iatsz = struct.unpack_from('<II', d, pe + 24 + 112 + 12 * 8)
imp, _ = struct.unpack_from('<II', d, pe + 24 + 112 + 8)
o = fo(imp); slot = {}
while True:
    oft, ts, fc, nmr, ft = struct.unpack_from('<IIIII', d, o)
    if oft == 0 and nmr == 0: break
    k = fo(oft); sidx = (ft - iatrva) // 8
    while True:
        v = struct.unpack_from('<Q', d, k)[0]
        if v == 0: break
        q = fo(v) + 2
        slot[sidx] = d[q:d.index(b'\0', q)].decode(); k += 8; sidx += 1
    o += 20
krumm = 0; got = set()
for k in range(0, len(txt) - 7, 4):
    w, w2 = struct.unpack_from('<II', txt, k)
    if (w & 0x9F00001F) == 0x90000009 and (w2 & 0xFFC003FF) == 0xF9400129:
        immlo = (w >> 29) & 3; immhi = (w >> 5) & 0x7FFFF
        if immhi >= (1 << 18): immhi -= (1 << 19)
        tgt = ((((base + trva + k) >> 12) + ((immhi << 2) | immlo)) << 12) + ((w2 >> 10 & 0xFFF) * 8)
        off = tgt - (base + iatrva)
        if off < 0 or off % 8 or (off // 8) not in slot: krumm += 1
        else: got.add(slot[off // 8])
print("krumm=%d" % krumm)
print("sleepex=%d" % ("SleepEx" in slot.values()))
print("getroffen=" + ",".join(sorted(got)))
PY
)
eval "$(echo "$AUS" | sed 's/=/="/;s/$/"/')"
[ "$krumm" = "0" ] && ok "kein ADRP/LDR-Ziel ausserhalb der IAT" || bad "$krumm Paare zielen neben die IAT"
[ "$sleepex" = "1" ] && ok "der Import SleepEx steht in der Tabelle (Versuchsaufbau hat einen Benutzerimport)" || bad "kein Benutzerimport -- der Fall ist nicht erzeugt"
case ",$getroffen," in *",GetStdHandle,"*) ok "GetStdHandle wird gerufen";; *) bad "GetStdHandle fehlt ($getroffen)";; esac
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
