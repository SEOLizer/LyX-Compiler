#!/usr/bin/env bash
# tests/win_arm64_selbstbau_2795_test.sh — #2795: lyxc nach windows-arm64
# uebersetzen und das Erzeugnis pruefen.
#
# Warum dieser Test NEBEN tests/win_arm64_builtins_2795_test.sh steht: der
# andere misst ein kleines Pruefprogramm, dieses den Compiler selbst — 10,3 MB
# Code aus jeder Ecke des Backends. Zwei Befunde hingen genau daran und an
# keinem kleinen Programm:
#   * Der Codepuffer stand fest auf 512 KiB. Bis 1.2.60B ohne jede Pruefung
#     (stiller Schreibzugriff hinter das Ende), danach mit Abweisung — und
#     damit war der Selbstbau eine Groessengrenze. Jetzt waechst er wie
#     wxb_cGrow in win_x86.lyx.
#   * `getpid` (Builtin 65) fehlte im Windows-Zweig. Aufgefallen ist es NUR
#     hier: lyxc selbst ruft es, kein Testprogramm tat das.
#
# Der Selbstbau ist ausserdem der einzige Lauf, der jede Builtin-Senkung des
# Backends wirklich anfasst. Ein ARM64-PE laeuft hier nicht (kein Geraet, und
# wine bringt keinen ARM64-Emulator mit), geprueft wird deshalb das ERZEUGNIS:
# Maschinentyp, Sektionen, NULL rohe Syscalls, kein unpatchter BL-Platzhalter,
# jedes ADRP/LDR-Paar auf einem benannten IAT-Platz.
#
# Laufzeit: ein windows-arm64-Bau des Compilers (~90 s).
set -uo pipefail
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
# Der Selbstbau braucht mehr als die Vorgaben des Waechters: mit den 4 GiB
# und 60 s aus lib/lyxc_guard.sh endete er mit Signal 11 bzw. rc 124 -- beides
# saehe wie ein Backend-Fehler aus und waere keiner. Gemessen 2026-12-07:
# ~90 s, Spitzenbedarf unter 12 GiB virtuell (mmap-je-Allokation).
LYXC_VM_KB=$(( 12 * 1024 * 1024 )); LYXC_TIMEOUT=600
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
pruefe() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$3', erhalten '$2')"; fi; }

# Gedeckelt laeuft es ueber lib/lyxc_guard.sh (LYXC_VM_KB oben) -- ein
# Fehlgriff im Backend trifft sonst den groessten Verbraucher im System.
"$LYXC" --std-path=. --target=windows-arm64 src/lyxc.lyx -o "$TMP/lyxc.exe" > "$TMP/bau.log" 2>&1
rc=$?
if [ $rc -ne 0 ] || [ ! -s "$TMP/lyxc.exe" ]; then
  bad "lyxc uebersetzt sich nach windows-arm64 (rc=$rc)"
  grep -iE "error|interner" "$TMP/bau.log" | head -3
  echo "$PASS PASS, $FAIL FAIL"
  exit 1
fi
ok "lyxc uebersetzt sich nach windows-arm64 ($(stat -c %s "$TMP/lyxc.exe") Byte)"

AUS=$(python3 - "$TMP/lyxc.exe" <<'PY'
import sys, struct
d = open(sys.argv[1], 'rb').read()
pe = struct.unpack_from('<I', d, 0x3c)[0]
print("machine=%#x" % struct.unpack_from('<H', d, pe + 4)[0])
nsec = struct.unpack_from('<H', d, pe + 6)[0]
print("sektionen=%d" % nsec)
optsz = struct.unpack_from('<H', d, pe + 20)[0]
base = struct.unpack_from('<Q', d, pe + 24 + 24)[0]
sec = {}
for i in range(nsec):
    o = pe + 24 + optsz + i * 40
    nm = d[o:o+8].rstrip(b'\0').decode()
    sec[nm] = struct.unpack_from('<IIII', d, o + 8)
print("namen=" + " ".join(sorted(sec)))
tvs, trva, traw, tptr = sec['.text']
txt = d[tptr:tptr+traw]
print("svc=%d" % sum(1 for k in range(0, len(txt)-3, 4) if txt[k:k+4] == b'\x01\x00\x00\xd4'))
print("blnull=%d" % sum(1 for k in range(0, len(txt)-3, 4) if txt[k:k+4] == b'\x00\x00\x00\x94'))
iatrva, iatsz = struct.unpack_from('<II', d, pe + 24 + 112 + 12 * 8)
print("iat_ausgerichtet=%s" % ("ja" if (base + iatrva) % 8 == 0 else "nein"))
def fo(rva):
    for nm, (vs, r, raw, ptr) in sec.items():
        if r <= rva < r + max(vs, raw): return ptr + (rva - r)
imp, impsz = struct.unpack_from('<II', d, pe + 24 + 112 + 1 * 8)
o = fo(imp); slot = {}
while True:
    oft, ts, fc, nmr, ft = struct.unpack_from('<IIIII', d, o)
    if oft == 0 and nmr == 0: break
    k = fo(oft); sidx = (ft - iatrva) // 8
    while True:
        v = struct.unpack_from('<Q', d, k)[0]
        if v == 0: break
        q = fo(v) + 2
        slot[sidx] = d[q:d.index(b'\0', q)].decode()
        k += 8; sidx += 1
    o += 20
krumm = 0; getroffen = {}
for k in range(0, len(txt)-7, 4):
    w, w2 = struct.unpack_from('<II', txt, k)
    if (w & 0x9F00001F) == 0x90000009 and (w2 & 0xFFC003FF) == 0xF9400129:
        immlo = (w >> 29) & 3; immhi = (w >> 5) & 0x7FFFF
        if immhi >= (1 << 18): immhi -= (1 << 19)
        tgt = ((((base + trva + k) >> 12) + ((immhi << 2) | immlo)) << 12) + ((w2 >> 10 & 0xFFF) * 8)
        off = tgt - (base + iatrva)
        if off < 0 or off % 8 or (off // 8) not in slot: krumm += 1
        else: getroffen[slot[off // 8]] = getroffen.get(slot[off // 8], 0) + 1
print("iat_krumm=%d" % krumm)
print("getroffen=" + ",".join(sorted(getroffen)))
PY
)
eval "$(echo "$AUS" | sed 's/=/="/;s/$/"/')"

pruefe "Maschinentyp ist ARM64"                      "$machine" "0xaa64"
pruefe "vier Sektionen"                              "$sektionen" "4"
pruefe "Sektionsnamen"                               "$namen" ".data .rdata .reloc .text"
pruefe "kein roher Linux-Syscall (SVC) im ganzen Compiler" "$svc" "0"
pruefe "kein unpatchter BL-Platzhalter"              "$blnull" "0"
pruefe "Thunk-Feld der Importtabelle 8-ausgerichtet" "$iat_ausgerichtet" "ja"
pruefe "kein ADRP/LDR-Ziel neben einem IAT-Platz"    "$iat_krumm" "0"

# Der Compiler liest und schreibt Dateien: diese vier MUESSEN vorkommen.
# Ein Erzeugnis, das nur ExitProcess ruft, waere von einer Zaehlung ueber
# "mindestens ein Import" ebenfalls erfuellt.
for f in CreateFileA ReadFile WriteFile CloseHandle GetStdHandle; do
  case ",$getroffen," in
    *",$f,"*) ok "$f wird gerufen" ;;
    *) bad "$f fehlt im selbstgebauten Compiler" ;;
  esac
done

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
