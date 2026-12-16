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
datei_call() { # name, hexnummer, aufruf
  printf 'fn main(): int64 {\n  var b: int64 := mmap(0, 64, 3, 34, -1, 0);\n  var r: int64 := %s;\n  return r;\n}\n' "$3" > "$TMP/d_$1.lyx"
  if ! "$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/d_$1.lyx" -o "$TMP/d_$1.bin" >/dev/null 2>&1; then
    echo "FAIL $1: uebersetzt nicht fuer macosx64"; FAIL=$((FAIL+1)); return
  fi
  local mit; mit="$(python3 "$TMP/nums.py" "$TMP/d_$1.bin")"
  local neu; neu="$(python3 - "$BASIS" "$mit" "$TMP" <<'PY'
import sys
b = set(map(int, sys.argv[1].split())); m = set(map(int, sys.argv[2].split()))
mm = b | {0x20000C5}   # der mmap im Programmkopf
print(" ".join(hex(x) for x in sorted(m - mm)))
PY
)"
  if [ "$neu" = "$(printf '0x%x' "$2")" ]; then echo "PASS $1 -> $(printf '0x%X' "$2") und sonst nichts Neues"; PASS=$((PASS+1))
  else echo "FAIL $1: neue Nummern '$neu', erwartet $(printf '0x%x' "$2")"; FAIL=$((FAIL+1)); fi
}
datei_call open   $((0x2000005)) 'open("/x"c, 0, 0)'
datei_call read   $((0x2000003)) 'read(3, b, 8)'
datei_call close  $((0x2000006)) 'close(3)'
datei_call lseek  $((0x20000C7)) 'lseek(3, 0, 0)'
datei_call unlink $((0x200000A)) 'unlink("/x"c)'
datei_call mkdir  $((0x2000088)) 'mkdir("/x"c, 493)'
datei_call rmdir  $((0x2000089)) 'rmdir("/x"c)'
datei_call rename $((0x2000080)) 'rename("/x"c, "/y"c)'

# Eine Linux-Nummer ohne BSD-Entsprechung (stat = 4) weist die Uebersetzung
# laut ab, statt die Nummer stehen zu lassen (Linux 4 ist BSD write).
printf 'fn main(): int64 { var b: int64 := mmap(0, 256, 3, 34, -1, 0); return stat("/x"c, b); }\n' > "$TMP/unb.lyx"
"$LYXC" --target=macosx64 --std-path="$ROOT" "$TMP/unb.lyx" -o "$TMP/unb.bin" > "$TMP/unb.log" 2>&1; rc=$?
if [ "$rc" -eq 1 ] && grep -q "macOS-Backend kennt Linux-Syscall 4 nicht" "$TMP/unb.log"; then
  echo "PASS unbekannte Nummer: Abbruch rc 1 mit Meldung"; PASS=$((PASS+1))
else echo "FAIL unbekannte Nummer: rc=$rc $(head -c 200 "$TMP/unb.log")"; FAIL=$((FAIL+1)); fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
