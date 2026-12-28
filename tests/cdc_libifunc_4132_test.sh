#!/usr/bin/env bash
# tests/cdc_libifunc_4132_test.sh -- #4132: eine Vertragsbibliothek, deren Code
# beim Binden vor dem seccomp-Filter liefe (IFUNC, auch IRELATIVE ohne Symbol,
# DF_1_INITFIRST), wird beim Bau abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v gcc >/dev/null 2>&1 || { echo "HINWEIS: gcc fehlt"; exit 0; }
command -v readelf >/dev/null 2>&1 || { echo "HINWEIS: readelf fehlt"; exit 0; }
[ "$(uname -m)" = x86_64 ] || { echo "HINWEIS: nur x86-64"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
cd "$TMP" || exit 1
ulimit -c 0

printf 'long foo_add(long a, long b) { return a + b; }\n' > glatt.c
IF='static long impl(long a, long b) { return a + b; }
static void *waehle(void) { return impl; }'
printf '%s\nlong foo_add(long, long) __attribute__((ifunc("waehle")));\n' "$IF" > ifunc.c
printf '%s\nstatic long h(long, long) __attribute__((ifunc("waehle")));\nlong foo_add(long a, long b) { return h(a, b); }\n' "$IF" > irel.c
gcc -shared -fPIC -o glatt.so glatt.c && gcc -shared -fPIC -o ifunc.so ifunc.c \
  && gcc -shared -fPIC -O0 -o irel.so irel.c && gcc -shared -fPIC -Wl,-z,initfirst -o erst.so glatt.c \
  && gcc -shared -fPIC -Wl,--hash-style=sysv -o sysv.so ifunc.c || exit 1
# Vorbedingung: die Proben erzeugen den Fall wirklich.
readelf -rW irel.so | grep -q R_X86_64_IRELATIVE || nok vorbedingung_irel "keine IRELATIVE"
readelf -sW --dyn-syms irel.so | grep -q IFUNC.*foo_add && nok vorbedingung_irel "exportiert doch IFUNC"
readelf -sW ifunc.so | grep -q 'IFUNC.*foo_add' || nok vorbedingung_ifunc "kein IFUNC"
readelf -dW erst.so | grep -q INITFIRST || nok vorbedingung_initfirst "Flag fehlt"

bau() {   # bau NAME RECHTEZEILE -> RC, NAME.log
  cat > "$1.lyx" <<EOC
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$TMP/$1.so";
$2
fn main(): int64 { PrintInt(foo_add(40, 2)); PrintStr("\\n"c); return 0; }
EOC
  printf 'contract foo_add link=%s lib=%s.so sha256=%s abi=sysv64 params=2 owner=t effects=none\n' "$TMP/$1.so" "$1" "$(sha256sum "$1.so" | cut -d' ' -f1)" > "$1.pol"
  rm -f "$1"; timeout 300 "$LYXC" "$1.lyx" --std-path="$ROOT" --flow=explicit --flow-trust="$1.pol" -o "$1" > "$1.log" 2>&1; RC=$?
}
abgewiesen() {   # abgewiesen NAME MUSTER
  bau "$1" '@capabilities([system.exit])'
  if [ $RC != 0 ] && [ ! -e "$1" ] && grep -q "$2" "$1.log"; then ok "$1_abgewiesen"
  else nok "$1_abgewiesen" "rc $RC $(grep -m3 -e error -e LYX "$1.log")"; fi
}
abgewiesen ifunc 'IFUNC-Symbol'
abgewiesen sysv  'IFUNC-Symbol'
abgewiesen irel  'IRELATIVE'
abgewiesen erst  'DF_1_INITFIRST'
# Gegenprobe: die glatte Bibliothek baut und laeuft.
bau glatt '@capabilities([system.exit])'
out="$(timeout 30 ./glatt 2>&1)"
if [ $RC = 0 ] && [ "$out" = 42 ]; then ok glatt_laeuft; else nok glatt_laeuft "rc $RC $out $(grep -m3 error glatt.log)"; fi
# Ohne Filter gibt es nichts zu umgehen.
bau ifunc ''
if [ $RC = 0 ] && [ "$(timeout 30 ./ifunc 2>&1)" = 42 ]; then ok ohne_filter_baut; else nok ohne_filter_baut "rc $RC $(grep -m3 error ifunc.log)"; fi
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
