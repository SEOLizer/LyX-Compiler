#!/usr/bin/env bash
# tests/cdc_libpruefung_4132_test.sh -- #4132: der SHA-256 einer Vertrags-
# bibliothek wird beim Programmstart erneut geprueft, vor ihren Konstruktoren.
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

# Die eingebauten Bytes sind die der Assemblerquelle.
if command -v as >/dev/null 2>&1 && command -v objcopy >/dev/null 2>&1; then
  as --64 -o lp.o "$ROOT/tools/libpruefung_x86.s" && objcopy -O binary --only-section=.text lp.o lp.bin
  a="$(od -An -v -tx1 lp.bin | tr -d ' \n')"
  b="$(sed -n '/fn LpCode(i/,/^}/s/.*return "\([0-9a-f]*\)"c;.*/\1/p' "$ROOT/src/backend/libpruefung_kern.lyx" | tr -d '\n')"
  if [ -n "$a" ] && [ "$a" = "$b" ]; then ok bytes_wie_quelle; else nok bytes_wie_quelle "${#a} gegen ${#b} Ziffern"; fi
fi

cat > foo.c <<'EOC'
#include <unistd.h>
__attribute__((constructor)) static void s(void) { write(1, "KONSTRUKTOR\n", 12); }
long foo_add(long a, long b) { return a + b; }
EOC
gcc -shared -fPIC -o basis.so foo.c || exit 1
# auffuellen MOD -> libfoo.so mit Laenge = MOD (mod 64): die Randfaelle des Polsters
auffuellen() { cp basis.so libfoo.so; local n; n=$(( ($1 - $(stat -c %s libfoo.so) % 64 + 64) % 64 )); head -c "$n" /dev/zero >> libfoo.so; }
baue() {   # baue NAME LINK RECHTEZEILE
  cat > "$1.lyx" <<EOC
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$2";
$3
fn main(): int64 { PrintInt(foo_add(40, 2)); PrintStr("\\n"c); return 0; }
EOC
  printf 'contract foo_add link=%s lib=libfoo.so sha256=%s abi=sysv64 params=2 owner=t effects=none\n' "$2" "$(sha256sum libfoo.so | cut -d' ' -f1)" > "$1.pol"
  timeout 300 "$LYXC" "$1.lyx" --std-path="$ROOT" --flow=explicit --flow-trust="$1.pol" -o "$1" > "$1.log" 2>&1 || nok "bau_$1" "$(grep -m3 error "$1.log")"
}
pruefe() {   # pruefe NAME PROGRAMM
  LD_LIBRARY_PATH="$TMP" timeout 30 "./$2" > aus 2>&1; local rc=$?
  if [ $rc = 0 ] && grep -qx 42 aus; then ok "$1_unveraendert"; else nok "$1_unveraendert" "rc $rc $(head -3 aus)"; fi
  cp libfoo.so heil; printf x >> libfoo.so
  LD_LIBRARY_PATH="$TMP" timeout 30 "./$2" > aus 2>&1; rc=$?
  if [ $rc = 126 ] && grep -q 'weicht vom SHA-256' aus && ! grep -q KONSTRUKTOR aus; then ok "$1_geaendert"
  else nok "$1_geaendert" "rc $rc $(head -3 aus)"; fi
  cp heil libfoo.so
}
for m in 0 1 55 56 63; do auffuellen $m; baue "m$m" "$TMP/libfoo.so" '@capabilities([system.exit])'; pruefe "rest$m" "m$m"; done
auffuellen 7
baue name libfoo.so '@capabilities([system.exit])'; pruefe soname name
baue ohne "$TMP/libfoo.so" '';                      pruefe ohne_capabilities ohne
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
