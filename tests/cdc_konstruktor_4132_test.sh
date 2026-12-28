#!/usr/bin/env bash
# tests/cdc_konstruktor_4132_test.sh -- #4132: Konstruktoren geladener
# Bibliotheken laufen UNTER dem seccomp-Filter des Programms (DT_PREINIT_ARRAY).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v gcc >/dev/null 2>&1 || { echo "HINWEIS: gcc fehlt"; exit 0; }
[ "$(uname -m)" = x86_64 ] || { echo "HINWEIS: nur x86-64"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
cd "$TMP" || exit 1
ulimit -c 0
cat > foo.c <<'EOF'
#include <stdio.h>
#include <unistd.h>
__attribute__((constructor)) static void s(void) {
  write(2, "KONSTRUKTOR\n", 12);
  FILE *f = fopen("marke", "w"); if (f) { fputs("x", f); fclose(f); }
}
long foo_add(long a, long b) { return a + b; }
EOF
gcc -shared -fPIC -o libfoo.so foo.c || exit 1
lauf() {   # lauf NAME RECHTE -> RC, aus
  cat > "$1.lyx" <<EOF
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$TMP/libfoo.so";
@capabilities([$2])
fn main(): int64 { PrintInt(foo_add(40, 2)); PrintStr("\n"c); return 0; }
EOF
  timeout 300 "$LYXC" "$1.lyx" --std-path="$ROOT" -o "$1" > "$1.log" 2>&1 || nok "bau_$1" "$(grep -m3 error "$1.log")"
  rm -f marke; timeout 30 "./$1" > aus 2>&1; RC=$?
}
lauf eng 'fs.read'
if grep -q KONSTRUKTOR aus && [ ! -e marke ] && [ $RC = 159 ]; then ok konstruktor_schreiben_gesperrt
else nok konstruktor_schreiben_gesperrt "rc $RC marke=$(ls marke 2>/dev/null) $(head -2 aus)"; fi
# Gegenprobe: mit dem Recht schreibt derselbe Konstruktor, und main laeuft.
lauf weit 'fs.read, fs.write, fs.create'
if [ $RC = 0 ] && [ -s marke ] && grep -qx 42 aus; then ok konstruktor_mit_recht
else nok konstruktor_mit_recht "rc $RC $(head -3 aus)"; fi
# Ein Lader, der DT_PREINIT_ARRAY nicht kennt: main holt die Installation nach.
# Der Konstruktor kommt dann durch, der verbotene Aufruf in main nicht.
cat > spaet.lyx <<EOF
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$TMP/libfoo.so";
@capabilities([fs.read])
fn main(): int64 { PrintInt(foo_add(40, 2)); PrintStr("\\n"c); var fd: int64 := open("neu"c, 65, 420); PrintStr("offen\\n"c); return 0; }
EOF
if command -v python3 >/dev/null 2>&1; then
  timeout 300 "$LYXC" spaet.lyx --std-path="$ROOT" -o spaet > spaet.log 2>&1 || nok bau_spaet "$(grep -m3 error spaet.log)"
  # PT_DYNAMIC: die Kennungen 32/33 durch eine unbekannte ersetzen.
  python3 -I - <<'PY'
import struct
d = bytearray(open("spaet", "rb").read())
phoff = struct.unpack_from("<Q", d, 32)[0]; n = struct.unpack_from("<H", d, 56)[0]; weg = 0
for i in range(n):
    t, _, off = struct.unpack_from("<IIQ", d, phoff + i * 56)
    if t == 2:
        while struct.unpack_from("<Q", d, off)[0]:
            if struct.unpack_from("<Q", d, off)[0] in (32, 33):
                struct.pack_into("<Q", d, off, 0x6000000d); weg += 1
            off += 16
assert weg == 2
open("ohne", "wb").write(d)
PY
  chmod +x ohne; rm -f marke neu; timeout 30 ./ohne > aus 2>&1; RC=$?
  if [ $RC = 159 ] && [ -s marke ] && grep -qx 42 aus && [ ! -e neu ] && ! grep -q offen aus; then ok ohne_preinit_trotzdem_gefiltert
  else nok ohne_preinit_trotzdem_gefiltert "rc $RC $(head -3 aus)"; fi
fi
# extern zusammen mit path: (Landlock) und Proxy (process.exec), strict.
cat > beide.lyx <<EOF
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$TMP/libfoo.so";
@capabilities([fs.read(path: "/etc"), fs.write, fs.create, process.exec(path: "/bin/true"), io.fd, io.wait, process.signal, system.time])
fn main(): int64 { var fd: int64 := open("/etc/hostname"c, 0, 0); if (fd < 0) { return 1; } PrintInt(foo_add(40, 2)); PrintStr("\\n"c); return 0; }
EOF
timeout 300 "$LYXC" beide.lyx --std-path="$ROOT" -o beide > beide.log 2>&1 || nok bau_beide "$(grep -m3 error beide.log)"
timeout 30 ./beide > aus 2>&1; RC=$?
if [ $RC = 0 ] && grep -qx 42 aus && [ "$(grep -c KONSTRUKTOR aus)" = 1 ]; then ok landlock_und_proxy; else nok landlock_und_proxy "rc $RC $(head -4 aus)"; fi
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
