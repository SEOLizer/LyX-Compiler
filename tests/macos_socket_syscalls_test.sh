#!/usr/bin/env bash
# tests/macos_socket_syscalls_test.sh — macOS-Backend emittiert die BSD-Socket-
# Syscallnummern (Issue #1017, vormals wp06_macos_socket).
#
# tests/wp06_macos_socket.lyx dokumentiert im Kopf genau diese Zuordnung, hat
# sie aber durch AUSFÜHREN geprüft — und lief in der Linux-Suite mit. Dort
# scheiterte er zwangsläufig: die macOS-Konstanten (MACOS_SOL_SOCKET usw.)
# bedeuten unter Linux etwas anderes, `sys_setsockopt` gab einen Fehler zurück.
#
# Prüfbar ist die Zuordnung auf Linux trotzdem — nur eben am erzeugten Binary
# statt an seinem Verhalten: mit `--target=macosx64` entsteht ein Mach-O, und
# die Nummern stehen als Konstanten im Code.
#
# Die Quelle steht hier im Test und ruft ALLE ZEHN Syscalls auf. Der alte
# Test rief nur sechs davon auf, dokumentierte im Kopf aber zehn — die vier
# übrigen (connect, accept, sendto, recvfrom) waren nie geprüft.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

cat > "$TMP/socks.lyx" <<'EOF'
import std.io;
import std.net.types;

// Beruehrt jeden der zehn Socket-Builtins genau einmal, damit das Backend
// fuer jeden die BSD-Nummer emittieren muss. Ausgefuehrt wird nichts — der
// Test prueft das erzeugte Mach-O.
fn main(): int64 {
  var fd: int64 := sys_socket(MACOS_AF_INET, MACOS_SOCK_STREAM, MACOS_IPPROTO_TCP);
  var buf: int64 := mmap(0, 64, 3, 34, -1, 0);
  sys_setsockopt(fd, MACOS_SOL_SOCKET, MACOS_SO_REUSEADDR, buf, 4);
  sys_getsockopt(fd, MACOS_SOL_SOCKET, MACOS_SO_TYPE, buf, buf);
  sys_bind(fd, buf, 16);
  sys_listen(fd, 1);
  sys_accept(fd, buf, buf);
  sys_connect(fd, buf, 16);
  sys_sendto(fd, buf, 4, 0, 0, 0);
  sys_recvfrom(fd, buf, 4, 0, 0, 0);
  sys_shutdown(fd, 2);
  sys_close(fd);
  munmap(buf, 64);
  return 0;
}
EOF

if ! "$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/socks.lyx" -o "$TMP/mac.bin" >/dev/null 2>&1; then
  echo "FAIL uebersetzt nicht fuer --target=macosx64"
  echo "Ergebnis: 0 PASS, 1 FAIL"
  exit 1
fi
echo "PASS uebersetzt fuer macosx64"; PASS=$((PASS+1))

# Mach-O 64-bit little endian: cf fa ed fe
magic=$(head -c 4 "$TMP/mac.bin" | od -An -tx1 | tr -d ' \n')
if [ "$magic" = "cffaedfe" ]; then
  echo "PASS Mach-O-Magic"; PASS=$((PASS+1))
else
  echo "FAIL Mach-O-Magic: $magic erwartet cffaedfe"; FAIL=$((FAIL+1))
fi

# Die im Testkopf dokumentierte Zuordnung Linux-Nummer -> BSD-Nummer.
check_num() { # name, hexnummer
  if python3 - "$TMP/mac.bin" "$2" <<'PY'
import struct, sys
data = open(sys.argv[1], "rb").read()
num  = int(sys.argv[2], 16)
sys.exit(0 if struct.pack("<I", num) in data else 1)
PY
  then echo "PASS $1 ($2)"; PASS=$((PASS+1))
  else echo "FAIL $1 ($2) nicht im Code"; FAIL=$((FAIL+1)); fi
}

check_num sys_socket     0x2000061
check_num sys_connect    0x2000062
check_num sys_accept     0x200001E
check_num sys_sendto     0x2000085
check_num sys_recvfrom   0x200001D
check_num sys_shutdown   0x2000086
check_num sys_bind       0x2000068
check_num sys_listen     0x200006A
check_num sys_setsockopt 0x2000069
check_num sys_getsockopt 0x2000076


# --- #3335: Datei-Syscalls -------------------------------------------------
# Je Builtin EIN Programm. Verglichen wird die Menge der Syscall-Nummern im
# Mach-O mit der eines leeren Programms: der Unterschied muss GENAU die eine
# BSD-Nummer sein. Das sieht beide Seiten -- die richtige Nummer fehlt nicht,
# und eine falsche (bis 1.3.5G wurde open zu close, close zu read, und
# read/lseek/unlink/mkdir/rename blieben Linux-Nummern) kommt nicht dazu.
cat > "$TMP/nums.py" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
s = set()
for i in range(len(d) - 12):
    if d[i] == 0xB8 and d[i+5:i+7] == b"\x0f\x05":
        s.add(struct.unpack("<I", d[i+1:i+5])[0])
    if d[i] == 0x48 and d[i+1] == 0xB8 and d[i+10:i+12] == b"\x0f\x05":
        s.add(struct.unpack("<Q", d[i+2:i+10])[0])
print(" ".join(str(x) for x in sorted(s)))
PY
echo 'fn main(): int64 { return 0; }' > "$TMP/leer.lyx"
"$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/leer.lyx" -o "$TMP/leer.bin" >/dev/null 2>&1
BASIS="$(python3 "$TMP/nums.py" "$TMP/leer.bin")"
# #3384: bis 1.3.20D blieben die Ladungen `mov rax, imm` fern vom `syscall`
# (Canary-Init 318, Abbruchpfade 231) Linux-Nummern -- SIGSYS auf echtem macOS.
# Dazu lagen die Daten im R-X-Segment.
if python3 -I - "$TMP/leer.bin" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
assert bytes.fromhex("48C7C03E010000") not in d, "getrandom 318 als Linux-Nummer"
assert bytes.fromhex("48C7C0E7000000") not in d, "exit_group 231 als Linux-Nummer"
ncmds = struct.unpack_from("<I", d, 16)[0]; o = 32; prot = {}
for _ in range(ncmds):
    c, n = struct.unpack_from("<II", d, o)
    if c == 0x19: prot[d[o+8:o+24].rstrip(b"\0").decode()] = struct.unpack_from("<I", d, o+60)[0]
    o += n
assert prot["__TEXT"] == 5 and prot["__DATA"] == 3, prot
PY
then echo "PASS keine Linux-Nummer im Leerprogramm, __TEXT r-x, __DATA rw"; PASS=$((PASS+1))
else echo "FAIL Linux-Nummer uebrig oder Daten nicht beschreibbar"; FAIL=$((FAIL+1)); fi
muster() { # name, datei, hex
  if python3 - "$2" "$3" <<'PY'
import sys
d = open(sys.argv[1], "rb").read()
sys.exit(0 if bytes.fromhex(sys.argv[2].replace(" ", "")) in d else 1)
PY
  then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: Bytemuster fehlt"; FAIL=$((FAIL+1)); fi
}
datei_call() { # name, erwartete Nummern (hex, durch Leerzeichen), aufruf
  printf 'fn main(): int64 {\n  var b: int64 := mmap(0, 512, 3, 34, -1, 0);\n  var r: int64 := %s;\n  return r;\n}\n' "$3" > "$TMP/d_$1.lyx"
  if ! "$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/d_$1.lyx" -o "$TMP/d_$1.bin" >/dev/null 2>&1; then
    echo "FAIL $1: uebersetzt nicht fuer macosx64"; FAIL=$((FAIL+1)); return
  fi
  local mit; mit="$(python3 "$TMP/nums.py" "$TMP/d_$1.bin")"
  local neu; neu="$(python3 - "$BASIS" "$mit" <<'PY'
import sys
b = set(map(int, sys.argv[1].split())); m = set(map(int, sys.argv[2].split()))
mm = b | {0x20000C5}   # der mmap im Programmkopf
print(" ".join(hex(x) for x in sorted(m - mm)))
PY
)"
  local soll; soll="$(python3 -c "import sys; print(' '.join(hex(x) for x in sorted(int(a,16) for a in sys.argv[1:])))" $2)"
  if [ "$neu" = "$soll" ]; then echo "PASS $1 -> $soll und sonst nichts Neues"; PASS=$((PASS+1))
  else echo "FAIL $1: neue Nummern '$neu', erwartet $soll"; FAIL=$((FAIL+1)); fi
}
datei_call open   0x2000005 'open("/x"c, 0, 0)'
datei_call read   0x2000003 'read(3, b, 8)'
datei_call close  0x2000006 'close(3)'
datei_call lseek  0x20000C7 'lseek(3, 0, 0)'
datei_call unlink 0x200000A 'unlink("/x"c)'
datei_call mkdir  0x2000088 'mkdir("/x"c, 493)'
datei_call rmdir  0x2000089 'rmdir("/x"c)'
datei_call rename 0x2000080 'rename("/x"c, "/y"c)'
# die acht Nummern, an denen der macOS-Bau von src/lyxc.lyx hing (#3335):
datei_call stat       0x2000152 'stat("/x"c, b)'
datei_call lstat      0x2000154 'lstat("/x"c, b)'
datei_call fstat      0x2000153 'sys_fstat(3, b)'
datei_call newfstatat '0x2000152 0x2000154 0x20001D6' 'sys_newfstatat(0 - 100, "/x"c, b, 0)'
datei_call getdents64 0x2000158 'getdents64(3, b, 256)'
datei_call nanosleep  0x200005D 'nanosleep(b, 0)'
datei_call clock      0x2000074 'clock_gettime(0, b)'
# getrandom steckt schon im Programmkopf (Canary-Init), neu ist also nichts:
datei_call getrandom  '' 'sys_getrandom(b, 8, 0)'
muster "getrandom -> getentropy" "$TMP/d_getrandom.bin" "B8 F4 01 00 02 0F 05"

# Bytemuster der Umrechnung (die Stubs laufen auf Linux nicht; hier gilt das Muster).
# open-Flags Linux -> BSD: O_CREAT 0x40 -> 0x200, O_TRUNC 0x200 -> 0x400, O_APPEND 0x400 -> 0x8,
# O_EXCL 0x80 -> 0x800, O_NONBLOCK 0x800 -> 0x4, O_DIRECTORY 0x10000 -> 0x100000,
# O_NOFOLLOW 0x20000 -> 0x100, O_CLOEXEC 0x80000 -> 0x1000000
muster "open O_CREAT 0x40 -> 0x200"       "$TMP/d_open.bin" "F7 C6 40 00 00 00 74 05 0D 00 02 00 00"
muster "open O_EXCL 0x80 -> 0x800"        "$TMP/d_open.bin" "F7 C6 80 00 00 00 74 05 0D 00 08 00 00"
muster "open O_TRUNC 0x200 -> 0x400"      "$TMP/d_open.bin" "F7 C6 00 02 00 00 74 05 0D 00 04 00 00"
muster "open O_APPEND 0x400 -> 0x8"       "$TMP/d_open.bin" "F7 C6 00 04 00 00 74 05 0D 08 00 00 00"
muster "open O_NONBLOCK 0x800 -> 0x4"     "$TMP/d_open.bin" "F7 C6 00 08 00 00 74 05 0D 04 00 00 00"
muster "open O_DIRECTORY 0x10000 -> 0x100000" "$TMP/d_open.bin" "F7 C6 00 00 01 00 74 05 0D 00 00 10 00"
muster "open O_NOFOLLOW 0x20000 -> 0x100" "$TMP/d_open.bin" "F7 C6 00 00 02 00 74 05 0D 00 01 00 00"
muster "open O_CLOEXEC 0x80000 -> 0x1000000" "$TMP/d_open.bin" "F7 C6 00 00 08 00 74 05 0D 00 00 00 01"
# Flags ohne BSD-Entsprechung (O_DIRECT 0x4000 ...) -> -EINVAL statt stilles Weglassen
muster "open: unbekannte Bits -> -EINVAL" "$TMP/d_open.bin" "F7 C6 3C 40 E4 FF 0F 85"
muster "open: Ergebnis -errno (jnc; neg rax)" "$TMP/d_open.bin" "B8 05 00 00 02 0F 05 73 03 48 F7 D8 C3"
muster "read: Fehler als -errno"          "$TMP/d_read.bin" "B8 03 00 00 02 0F 05 73 03 48 F7 D8 C3"
# stat: st_mode (u16 @4) -> Linux @24, st_size @96 -> @48
muster "stat: st_mode u16 -> u32 @24"     "$TMP/d_stat.bin" "0F B7 44 24 04 89 47 18"
muster "stat: st_size @96 -> @48"         "$TMP/d_stat.bin" "48 8B 44 24 60 48 89 47 30"
muster "stat: Fuellfelder @128/@136 per disp32" "$TMP/d_stat.bin" "48 C7 87 80 00 00 00 00 00 00 00"
# getdents: d_type @20 -> @18, Name @21 -> @19
muster "getdents: d_type und Name verschoben" "$TMP/d_getdents64.bin" "41 8A 40 14 41 88 40 12 FF C1 49 8D 70 15 49 8D 78 13"
# clock_gettime: nur REALTIME/REALTIME_COARSE, usec * 1000
muster "clock_gettime: usec -> nsec"      "$TMP/d_clock.bin" "8B 44 24 08 48 69 C0 E8 03 00 00"

# pipe/pread/pwrite/truncate, errno in Linux-Zaehlung, fcntl-Sperren (Rest von #3384)
datei_call pipe     0x200002A 'pipe(b)'
datei_call pread64  0x2000099 'sys_pread64(3, b, 1, 0)'
datei_call pwrite64 0x200009A 'sys_pwrite64(3, b, 1, 0)'
datei_call truncate 0x20000C8 'sys_truncate("/x"c, 0)'
muster "errno-Tabelle: BSD 35 (EAGAIN) -> 11, ab 36: 115 114 88" "$TMP/d_open.bin" "21 22 0B 73 72 58 59"
datei_call fcntl    0x200005C 'sys_fcntl(3, 6, 0)'
muster "fcntl: Kommando ueber 4 -> -EINVAL" "$TMP/d_fcntl.bin" "83 FE 04 77"

# Eine Linux-Nummer ohne BSD-Entsprechung (hier futex = 202) uebersetzt, meldet es
# beim Uebersetzen (warning:) und bricht erst dort ab, wo ein Programm sie erreicht:
# der Stub traegt den Text und beendet mit 1. Bis hier standen solche Nummern still
# als Linux-Nummer im Mach-O (Linux 4 ist BSD write); src/lyxc.lyx ist nur baubar,
# weil toter Code nicht den ganzen Bau verhindert.
printf 'fn main(): int64 { return sys_futex(0, 0, 0, 0, 0, 0); }\n' > "$TMP/unb.lyx"
"$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/unb.lyx" -o "$TMP/unb.bin" > "$TMP/unb.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ] && grep -q "^warning: macOS: Linux-Syscall 202 hat keine BSD-Entsprechung" "$TMP/unb.log"; then
  echo "PASS unbekannte Nummer: rc 0, Warnung mit Nummer"; PASS=$((PASS+1))
else echo "FAIL unbekannte Nummer: rc=$rc $(head -c 200 "$TMP/unb.log")"; FAIL=$((FAIL+1)); fi
muster "unbekannte Nummer: Stub meldet und beendet" "$TMP/unb.bin" "$(printf 'lyxc-macOS: Linux-Syscall 202 hat keine BSD-Entsprechung' | xxd -p | tr -d '\n')"

# Der macOS-x86_64-Compiler selbst muss baubar sein (tools/build_dist.sh macos-x86_64:
# --target=macosx64 --format=macho src/lyxc.lyx) -- bis hier hing das an acht Nummern.
# Selbstbau: ueber die 60 s des Guards (#1294) -- auf belasteter Maschine 70..100 s Wandzeit.
if (export LYXC_TIMEOUT=600 LYXC_VM_KB=8000000; "$LYXC" --target=macosx64 --format=macho --std-path="$ROOT" "$ROOT/src/lyxc.lyx" -o "$TMP/lyxc_mac" > "$TMP/lyxc_mac.log" 2>&1) \
   && [ "$(head -c 4 "$TMP/lyxc_mac" | od -An -tx1 | tr -d ' \n')" = "cffaedfe" ] && ! grep -q "^error" "$TMP/lyxc_mac.log"; then
  echo "PASS src/lyxc.lyx baut fuer macosx64 (Mach-O)"; PASS=$((PASS+1))
else echo "FAIL src/lyxc.lyx baut nicht fuer macosx64: $(grep -m1 error "$TMP/lyxc_mac.log")"; FAIL=$((FAIL+1)); fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
