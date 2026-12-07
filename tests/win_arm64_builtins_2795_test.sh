#!/usr/bin/env bash
# tests/win_arm64_builtins_2795_test.sh — #2795: windows-arm64 auf den Stand
# von win64 nachgezogen.
#
# BEFUND, der zu diesem Test fuehrte (gemessen am Erzeugnis, 1.2.60B):
#   * Das PE hatte KEINE beschreibbare Sektion. EmitARM64 legt fuer jeden
#     Zugriff auf eine Modulvariable einen Literal-Pool-Platz an
#     (LDR x9,[pc+8]; B +12; .quad 0) und merkt {Platz, gIdx}; die Adresse
#     backt der SCHREIBER. Der ELF-Weg tat das, der PE-Weg nicht — die .quad
#     blieb 0, jeder Zugriff las Adresse 0. Nichts meldete es.
#   * Der Windows-Zweig von emitBuiltinCall wies reine Rechnungen ab
#     (StrLen, IntToStr, Bitwerke): von 60 Testprogrammen uebersetzten
#     windows-arm64 acht, arm64-Linux 28 — bei identischem Rumpf.
#   * Vier Abbruchwege (throw, Zusicherung, Bereich, panic) und die
#     SIMD-Anlage emittierten `MOVZ x8,#93; SVC` bzw. mmap, also rohe
#     Linux-Syscalls im PE. Auf dem Geraet trifft die Nummer einen fremden
#     NT-Dienst: der Abbruch bricht nicht ab.
#
# WARUM AM ERZEUGNIS GEMESSEN WIRD: ein ARM64-PE laeuft hier nicht (kein
# Geraet, und wine bringt keinen ARM64-Emulator mit). Geprueft wird deshalb
# zweierlei, und beides deterministisch:
#   1. am PE: gebackene Adressen, Basisrelocations, Importtabelle, KEIN SVC,
#      kein unpatchter BL-Platzhalter, 8-Ausrichtung des Thunk-Feldes;
#   2. die WERTE derselben Builtin-Ruempfe auf linux-arm64 unter qemu — sie
#      gehen denselben IR-Weg und sind bis auf die Speicheranforderung
#      byteweise derselbe Code.
# Punkt 1 ist der Teil, der die Windows-Luecke bewacht.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
# #2048: den Emulator nur ueber lib/qemu.sh suchen -- beide Namen, eine Stelle.
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
pruefe() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$3', erhalten '$2')"; fi; }

# ---------------------------------------------------------------- Programme
cat > "$TMP/voll.lyx" <<'EOF'
import src.std.io
var zaehler: int64 := 41;
fn main(): int64 {
  zaehler := zaehler + 1;
  PrintInt(zaehler); PrintLn("");
  PrintLn(IntToStr(StrLen("abcdef")));
  PrintInt(rotl32(1, 31)); PrintLn("");
  PrintInt(popcount(255)); PrintLn("");
  PrintBool(true);
  PrintLn(FloatToStr(2.5, 6));
  PrintF64(1.5);
  var fd: int64 := sys_open("a.txt"c, 577, 420);
  var n: int64 := sys_write(fd, "hallo\n"c as int64, 6);
  var p: int64 := sys_seek(fd, 0, 0);
  sys_close(fd);
  var puffer: int64 := alloc(64);
  var fd2: int64 := sys_open("a.txt"c, 0, 0);
  var m: int64 := sys_read(fd2, puffer, 64);
  sys_close(fd2);
  sys_unlink("a.txt"c);
  var ts: int64 := alloc(16);
  clock_gettime(0, ts);
  var r: int64 := alloc(8);
  sys_getrandom(r, 8, 0);
  PrintInt(GetArgC() + n + p + m); PrintLn("");
  return 0;
}
EOF
# Ohne Datei-, Zeit- und Zufallsaufrufe: die Gegenprobe zur Zuordnung.
cat > "$TMP/schmal.lyx" <<'EOF'
import src.std.io
fn main(): int64 { PrintLn("nur Ausgabe"); return 0; }
EOF
cat > "$TMP/sock.lyx" <<'EOF'
fn main(): int64 { return sys_socket(2, 1, 0); }
EOF
# #2800: je Pfad-Id ein eigenes Programm. Getrennt, weil die Zuordnung sonst
# nicht messbar ist: liefen alle vier in einem Programm, waere jeder Import
# vorhanden und die Probe koennte nicht zeigen, WELCHER Fall ihn ruft.
cat > "$TMP/p546.lyx" <<'EOF'
import src.std.io
fn main(): int64 {
  var m: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0);
  if m > 0 { PrintStrLn("ok"); }
  return 0;
}
EOF
cat > "$TMP/p547.lyx" <<'EOF'
import src.std.io
fn main(): int64 {
  var st: int64 := alloc(144);
  PrintInt(stat("/tmp"c, st)); PrintStrLn("");
  return 0;
}
EOF
cat > "$TMP/p547l.lyx" <<'EOF'
import src.std.io
fn main(): int64 {
  var st: int64 := alloc(144);
  PrintInt(lstat("/tmp"c, st)); PrintStrLn("");
  return 0;
}
EOF
cat > "$TMP/p548.lyx" <<'EOF'
import src.std.io
fn main(): int64 {
  var b: int64 := alloc(256);
  PrintInt(readlink("/proc/self/exe"c, b, 256)); PrintStrLn("");
  return 0;
}
EOF
cat > "$TMP/p549.lyx" <<'EOF'
fn main(): int64 { return symlink("/tmp"c, "/tmp/lyx-probe"c); }
EOF

# ------------------------------------------------------- 1. PE-Pruefstueck
if ! "$LYXC" --std-path=. --target=windows-arm64 "$TMP/voll.lyx" -o "$TMP/voll.exe" > "$TMP/voll.log" 2>&1; then
  bad "windows-arm64 uebersetzt das Pruefprogramm"
  sed -n '1,8p' "$TMP/voll.log"
else
  ok "windows-arm64 uebersetzt das Pruefprogramm"
fi
"$LYXC" --std-path=. --target=windows-arm64 "$TMP/schmal.lyx" -o "$TMP/schmal.exe" > /dev/null 2>&1

cat > "$TMP/pe.py" <<'PY'
import sys, struct
d = open(sys.argv[1], 'rb').read()
pe = struct.unpack_from('<I', d, 0x3c)[0]
nsec = struct.unpack_from('<H', d, pe + 6)[0]
optsz = struct.unpack_from('<H', d, pe + 20)[0]
base = struct.unpack_from('<Q', d, pe + 24 + 24)[0]
sec = {}
for i in range(nsec):
    o = pe + 24 + optsz + i * 40
    nm = d[o:o+8].rstrip(b'\0').decode()
    vs, rva, raw, ptr = struct.unpack_from('<IIII', d, o + 8)
    ch = struct.unpack_from('<I', d, o + 36)[0]
    sec[nm] = (vs, rva, raw, ptr, ch)
out = {}
out['sektionen'] = " ".join(sorted(sec))
out['data_schreibbar'] = "ja" if ('.data' in sec and (sec['.data'][4] & 0x80000000)) else "nein"
tvs, trva, traw, tptr, _ = sec['.text']
txt = d[tptr:tptr+traw]
out['svc'] = sum(1 for k in range(0, len(txt)-3, 4) if txt[k:k+4] == b'\x01\x00\x00\xd4')
out['blnull'] = sum(1 for k in range(0, len(txt)-3, 4) if txt[k:k+4] == b'\x00\x00\x00\x94')
# Basisrelocations: jeder DIR64-Eintrag muss in .data zeigen
dvs, drva, draw, dptr, _ = sec['.data']
rvs, rrva, rraw, rptr, _ = sec['.reloc']
rdir, rdirsz = struct.unpack_from('<II', d, pe + 24 + 112 + 5 * 8)
o, ende, n_ok, n_bad = rptr, rptr + rvs, 0, 0
while o < ende:
    page, size = struct.unpack_from('<II', d, o)
    if size < 8: break
    for k in range((size - 8) // 2):
        e = struct.unpack_from('<H', d, o + 8 + k * 2)[0]
        if e == 0: continue
        if (e >> 12) != 10: n_bad += 1; continue
        fo = tptr + (page + (e & 0xFFF) - trva)
        val = struct.unpack_from('<Q', d, fo)[0]
        if base + drva <= val < base + drva + dvs: n_ok += 1
        else: n_bad += 1
    o += size
out['reloc_dir_groesse'] = "passt" if rdirsz == rvs else f"{rdirsz}!={rvs}"
out['reloc_in_data'] = n_ok
out['reloc_falsch'] = n_bad
# Importtabelle
iatrva, iatsz = struct.unpack_from('<II', d, pe + 24 + 112 + 12 * 8)
out['iat_ausgerichtet'] = "ja" if (base + iatrva) % 8 == 0 else "nein"
def fo(rva):
    for nm,(vs,r,raw,ptr,ch) in sec.items():
        if r <= rva < r + max(vs, raw): return ptr + (rva - r)
imp, impsz = struct.unpack_from('<II', d, pe + 24 + 112 + 1 * 8)
o = fo(imp); dlls = []; namen = {}; slot = {}
while True:
    oft, ts, fc, nmr, ft = struct.unpack_from('<IIIII', d, o)
    if oft == 0 and nmr == 0: break
    p = fo(nmr); dlls.append(d[p:d.index(b'\0', p)].decode().lower())
    k = fo(oft); s = (base + ft - (base + iatrva)) // 8
    while True:
        v = struct.unpack_from('<Q', d, k)[0]
        if v == 0: break
        q = fo(v) + 2
        nm = d[q:d.index(b'\0', q)].decode()
        namen[nm] = True; slot[s] = nm
        k += 8; s += 1
    o += 20
out['dlls'] = " ".join(sorted(dlls))
out['importe'] = len(namen)
# ADRP x9 + LDR x9,[x9,#imm] -> getroffene Importe
getroffen = {}; krumm = 0
for k in range(0, len(txt)-7, 4):
    w, w2 = struct.unpack_from('<II', txt, k)
    if (w & 0x9F00001F) == 0x90000009 and (w2 & 0xFFC003FF) == 0xF9400129:
        immlo = (w >> 29) & 3; immhi = (w >> 5) & 0x7FFFF
        if immhi >= (1 << 18): immhi -= (1 << 19)
        tgt = ((((base + trva + k) >> 12) + ((immhi << 2) | immlo)) << 12) + ((w2 >> 10 & 0xFFF) * 8)
        off = tgt - (base + iatrva)
        if off < 0 or off % 8 or (off // 8) not in slot: krumm += 1
        else: getroffen[slot[off // 8]] = getroffen.get(slot[off // 8], 0) + 1
out['iat_ziele_krumm'] = krumm
out['getroffen'] = ",".join(sorted(getroffen))
for k, v in out.items(): print(f"{k}={v}")
PY

eval "$(python3 "$TMP/pe.py" "$TMP/voll.exe" | sed 's/^/V_/;s/=/="/;s/$/"/')"
eval "$(python3 "$TMP/pe.py" "$TMP/schmal.exe" | sed 's/^/S_/;s/=/="/;s/$/"/')"

pruefe "PE hat vier Sektionen, .data darunter" "$V_sektionen" ".data .rdata .reloc .text"
pruefe ".data ist beschreibbar (MEM_WRITE)"   "$V_data_schreibbar" "ja"
pruefe "kein roher Linux-Syscall (SVC) im .text" "$V_svc" "0"
pruefe "kein unpatchter BL-Platzhalter (BL +0)"  "$V_blnull" "0"
pruefe "Thunk-Feld der Importtabelle 8-ausgerichtet" "$V_iat_ausgerichtet" "ja"
pruefe "kein ADRP/LDR-Ziel neben einem IAT-Platz"    "$V_iat_ziele_krumm" "0"
pruefe "Groesse im BaseReloc-Verzeichnis passt"      "$V_reloc_dir_groesse" "passt"
pruefe "keine Basisreloc ausserhalb von .data"       "$V_reloc_falsch" "0"
if [ "$V_reloc_in_data" -ge 1 ]; then ok "Modulvariablen-Adressen gebacken und per DIR64 verschiebbar ($V_reloc_in_data)"
else bad "keine DIR64-Reloc auf .data — die Adressplaetze blieben 0 (der Befund von #2795)"; fi
pruefe "drei DLLs plus System-CRT im Import"         "$V_dlls" "bcrypt.dll kernel32.dll msvcrt.dll user32.dll"

# Zuordnung ist nicht pauschal: beide Seiten messen.
for f in CreateFileA ReadFile WriteFile CloseHandle SetFilePointerEx DeleteFileA \
         GetSystemTimePreciseAsFileTime BCryptGenRandom __getmainargs GetStdHandle; do
  case ",$V_getroffen," in *",$f,"*) ok "$f wird aufgerufen" ;; *) bad "$f fehlt im Erzeugnis" ;; esac
done
for f in CreateFileA BCryptGenRandom __getmainargs GetSystemTimePreciseAsFileTime CreatePipe; do
  case ",$S_getroffen," in
    *",$f,"*) bad "$f wird auch ohne den zugehoerigen Aufruf gerufen (zu weite Zuordnung)" ;;
    *) ok "$f bleibt ungerufen, solange das Programm es nicht braucht" ;;
  esac
done

# ----------------------- 2. roher Syscall ohne Win32-Weg: lauter LAUFZEIT-Abbruch
#
# Die Ebene ist mit Absicht die Laufzeit und nicht der Bau. Gemessen: std/fs.lyx
# traegt readlink, stat und symlink; der Compiler ruft keine davon, uebersetzt
# sie aber alle. Eine Abweisung am Emit machte `lyxc --target=windows-arm64
# src/lyxc.lyx` unmoeglich, obwohl das Erzeugnis diese Wege nie nimmt -- der
# win64-Weg prueft deshalb am Erzeugnis (#2519). Geprueft wird hier BEIDES:
# dass gebaut wird UND dass im Erzeugnis der laute Abbruch steht statt einer
# Syscall-Nummer, die auf dem Geraet einen fremden NT-Dienst trifft.
if ! "$LYXC" --std-path=. --target=windows-arm64 "$TMP/sock.lyx" -o "$TMP/sock.exe" > "$TMP/sock.log" 2>&1; then
  bad "sys_socket baut nicht (die Abweisung gehoert in die Laufzeit, nicht in den Bau)"
  grep -iE "error|interner" "$TMP/sock.log" | head -2
else
  ok "sys_socket baut -- die Abweisung steht im Rumpf, nicht im Bau"
  svc_sock=$(python3 "$TMP/pe.py" "$TMP/sock.exe" | sed -n 's/^svc=//p')
  pruefe "kein roher Syscall im sys_socket-Erzeugnis" "$svc_sock" "0"
  # Der Text steht als Bytes im Code: die Meldung muss auf dem Geraet ohne
  # Werkzeug lesbar sein, und sie muss die ID nennen (575 = socket).
  if grep -aq "ohne Win32-Entsprechung (Builtin 575)" "$TMP/sock.exe"; then
    ok "das Erzeugnis traegt die Abbruchmeldung samt Builtin-ID"
  else
    bad "keine Abbruchmeldung mit ID im Erzeugnis -- der Rumpf ist stumm"
  fi
  # Gegenseite: ein Programm OHNE solchen Aufruf traegt den Text nicht.
  if grep -aq "ohne Win32-Entsprechung" "$TMP/schmal.exe"; then
    bad "die Abbruchmeldung steht auch in einem Programm ohne solchen Aufruf"
  else
    ok "die Abbruchmeldung entsteht nur fuer den betroffenen Aufruf"
  fi
fi

# ------------------------- 2b. Pfad- und Speicher-Ids auf Win32 (#2800)
#
# Zwei Seiten je Fall: der erwartete Import MUSS vorkommen, und der Import des
# NACHBARFALLS darf es nicht. Ohne die zweite Haelfte waere die Probe auch von
# einer Umsetzung erfuellt, die fuer jeden Pfadaufruf dasselbe tut -- und genau
# das ist der Unterschied zwischen stat und lstat.
imports_von() {
  "$LYXC" --std-path=. --target=windows-arm64 "$1" -o "$2" > "$TMP/p.log" 2>&1 || {
    echo "BAUFEHLER"; grep -iE "^error|interner" "$TMP/p.log" | head -1; return 0; }
  python3 "$TMP/pe.py" "$2" | sed -n 's/^getroffen=//p'
}
I546=$(imports_von "$TMP/p546.lyx"  "$TMP/p546.exe")
I547=$(imports_von "$TMP/p547.lyx"  "$TMP/p547.exe")
I547L=$(imports_von "$TMP/p547l.lyx" "$TMP/p547l.exe")
I548=$(imports_von "$TMP/p548.lyx"  "$TMP/p548.exe")
I549=$(imports_von "$TMP/p549.lyx"  "$TMP/p549.exe")

hat() { case ",$2," in *",$1,"*) return 0 ;; *) return 1 ;; esac }
soll()     { if hat "$2" "$3"; then ok "$1"; else bad "$1 (Importe: $3)"; fi }
sollnicht(){ if hat "$2" "$3"; then bad "$1 (Importe: $3)"; else ok "$1"; fi }

soll      "mmap ruft VirtualAlloc"                     VirtualAlloc              "$I546"
sollnicht "mmap ruft kein CreateFileMapping-Umfeld"    CreateFileA               "$I546"
soll      "stat folgt dem Link: CreateFileA"           CreateFileA               "$I547"
soll      "stat liest GetFileInformationByHandle"      GetFileInformationByHandle "$I547"
soll      "lstat folgt nicht: GetFileAttributesExA"    GetFileAttributesExA      "$I547L"
# stat und lstat tragen BEIDE Wege im Rumpf -- `flags` ist ein Laufzeitwert,
# die Entscheidung kann also nicht am Import haengen. (Diese Probe stand erst
# auf "stat ruft GetFileAttributesExA nicht" und war damit eine Aussage ueber
# den Uebersetzer, nicht ueber das Programm.) Geprueft wird deshalb, dass das
# GATTER da ist: TST w9,#0x100 auf AT_SYMLINK_NOFOLLOW, und beide Aufrufe.
# Ohne dieses Gatter waeren stat und lstat dasselbe -- und kein Test, der
# keinen Link anlegt, wuerde es merken.
soll      "stat traegt auch den lstat-Weg (Laufzeitgatter)" GetFileAttributesExA "$I547"
# TST w9,#0x100 = 7218013f (little endian: 3f 01 18 72)
if python3 -c "
import sys
d=open('$TMP/p547.exe','rb').read()
sys.exit(0 if b'\x3f\x01\x18\x72' in d else 1)"; then
  ok "AT_SYMLINK_NOFOLLOW wird geprueft -- stat und lstat sind nicht dasselbe"
else
  bad "kein Gatter auf AT_SYMLINK_NOFOLLOW: stat und lstat waeren gleich"
fi
soll      "readlink: CreateFileA"                      CreateFileA               "$I548"
soll      "readlink: GetFinalPathNameByHandleA"        GetFinalPathNameByHandleA "$I548"
sollnicht "readlink liest keine Dateiangaben"          GetFileInformationByHandle "$I548"
soll      "symlink prueft das Ziel auf Verzeichnis"    GetFileAttributesExA      "$I549"
soll      "symlink ruft CreateSymbolicLinkA"           CreateSymbolicLinkA       "$I549"

# Die Feldlage von struct stat ist GEMESSEN (#2802): st_mode liegt auf aarch64
# bei +16 und ist 4 Byte, auf x86-64 bei +24. Das Erzeugnis muss den
# aarch64-Platz schreiben -- sonst liest FileIsDir hier st_uid.
# STR w9,[x2,#16] = b9001049 (little endian: 49 10 00 b9)
if python3 -c "
import sys
d=open('$TMP/p547.exe','rb').read()
sys.exit(0 if b'\x49\x10\x00\xb9' in d else 1)"; then
  ok "st_mode wird auf den aarch64-Platz +16 geschrieben (#2802)"
else
  bad "st_mode landet nicht auf +16 -- das waere die x86-64-Feldlage"
fi

# ------------------------------------- 3. Werte auf linux-arm64 unter qemu
if [ -n "${QEMU_ARM64:-}" ] && [ -d /usr/aarch64-linux-gnu ]; then
  if "$LYXC" --std-path=. --target=arm64 "$TMP/voll.lyx" -o "$TMP/voll.arm" > /dev/null 2>&1; then
    ( cd "$TMP" && "$QEMU_ARM64" -L /usr/aarch64-linux-gnu ./voll.arm > "$TMP/arm.out" 2>&1 )
    erw=$(printf '42\n6\n2147483648\n8\ntrue\n2.500000\n1.500000\n13\n')   # 1 (argc) + 6 (geschrieben) + 0 (Lage) + 6 (gelesen)
    if [ "$(cat "$TMP/arm.out")" = "$erw" ]; then
      ok "gemeinsamer IR-Weg liefert auf linux-arm64 die richtigen WERTE"
    else
      bad "Werte auf linux-arm64 falsch: $(tr '\n' '|' < "$TMP/arm.out")"
    fi
  else
    bad "arm64 uebersetzt das Pruefprogramm nicht"
  fi
else
  echo "HINWEIS: QEMU fuer arm64 fehlt — Wertpruefung uebersprungen"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
