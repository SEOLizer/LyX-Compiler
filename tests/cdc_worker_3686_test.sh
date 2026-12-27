#!/usr/bin/env bash
# tests/cdc_worker_3686_test.sh -- #3686: eine fremde Bibliothek in einem Worker-Prozess
# (std.worker). Elternprozess ohne die Bibliothek; strict nur mit worker-Eintrag samt Hash.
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
cat > foo.c <<'EOF'
#include <stdio.h>
#include <unistd.h>
#include <sys/socket.h>
__attribute__((constructor)) static void start(void) {
  FILE *f = fopen("marke", "w"); if (f) { fprintf(f, "%d\n", (int)getpid()); fclose(f); }
}
long foo_add(long a, long b) { return a + b; }
long foo_netz(void) { return socket(2, 1, 0); }
EOF
gcc -shared -fPIC -o libfoo.so foo.c || exit 1
cat > worker.lyx <<EOF
import std.worker;
@cap(system.ffi) extern fn foo_add(a: int64, b: int64): int64 link "$TMP/libfoo.so";
@cap(system.ffi) extern fn foo_netz(): int64 link "$TMP/libfoo.so";
@capabilities([fs.read])
fn main(): int64 {
  var buf: int64 := alloc(64);
  while (true) {
    var n: int64 := WorkerRecv(buf, 64);
    if (n <= 0) { return 0; }
    var c: int64 := peek8(buf);
    if (c == 'a') { poke64(buf, foo_add(40, 2)); WorkerSend(buf, 8); }
    else if (c == 'n') { poke64(buf, foo_netz()); WorkerSend(buf, 8); }
    else if (c == 'g') { poke64(buf, 1000000000000); write(1, buf as pchar, 8); }
    else if (c == 'h') { while (true) { } }
    else { return 0; }
  }
  return 0;
}
EOF
cat > eltern.lyx <<EOF
import std.worker;
@capabilities([process.exec(path: "$TMP/worker"), io.fd, io.wait, process.signal, system.time, fs.read, fs.write])
fn ruf(c: int64, aus: int64): int64 {
  var h: int64 := WorkerStart("$TMP/worker"c);
  if (h <= 0) { return h; }
  var a: int64 := alloc(8);
  poke8(a, c);
  var r: int64 := WorkerCall(h, a, 1, aus, 8, 2000);
  WorkerStop(h);
  return r;
}
fn main(): int64 {
  var aus: int64 := alloc(8);
  if (ruf('a', aus) != 8) { return 1; }
  if (peek64(aus) != 42) { return 2; }
  if (ruf('n', aus) != WK_E_TOT) { return 3; }      // socket im Worker: nur er stirbt
  if (ruf('g', aus) != WK_E_GROESSE) { return 4; }  // Laenge aus dem Worker wird geprueft
  if (ruf('h', aus) != WK_E_FRIST) { return 5; }
  var h: int64 := WorkerStart("$TMP/worker"c);
  if (WorkerCall(h, aus, WK_MAX + 1, aus, 8, 100) != WK_E_GROESSE) { return 6; }
  if (WorkerCall(h, aus, 1, aus, 8, 2000) != WK_E_TOT) { return 7; }  // Befehl 42 = Ende
  if (ruf('a', aus) != 8) { return 8; }
  // der Proxy startet nur den Pfad aus path:
  if (WorkerStart("/bin/cat"c) != WK_E_START) { return 9; }
  PrintStr("eltern lebt\n"c);
  return 0;
}
EOF
SHAL="$(sha256sum libfoo.so | cut -d' ' -f1)"
printf '%s\n' "contract foo_add link=$TMP/libfoo.so lib=libfoo.so sha256=$SHAL abi=sysv64 params=2 owner=t effects=none" \
  "contract foo_netz link=$TMP/libfoo.so lib=libfoo.so sha256=$SHAL abi=sysv64 params=0 owner=t effects=none" > wpol
baue() { local n="$1"; shift; rm -f "$n"; timeout 120 "$LYXC" "$n.lyx" --std-path="$ROOT" -o "$n" "$@" > "$n.log" 2>&1; }
if baue worker --capability-profile=strict --flow-trust=wpol && grep -aqF "CDC-Ergebnis: PASS (ASSUMED)" worker.log
then ok worker_gebaut; else nok worker_gebaut "$(grep -a 'error\|CDC' worker.log | head -5)"; exit 1; fi
SHAW="$(sha256sum worker | cut -d' ' -f1)"
printf 'worker %s sha256=%s owner=team-w\n' "$TMP/worker" "$SHAW" > epol
if baue eltern --capability-profile=strict --flow-trust=epol && grep -aqF "CDC-Ergebnis: PASS (ASSUMED)" eltern.log \
   && grep -aqF "ASSUMED worker $TMP/worker owner=team-w" eltern.log
then ok eltern_strict; else nok eltern_strict "$(grep -a 'error\|CDC\|ASSUMED' eltern.log | head -8)"; exit 1; fi
if readelf -d eltern 2>/dev/null | grep -q libfoo; then nok eltern_ohne_bibliothek "DT_NEEDED"; else ok eltern_ohne_bibliothek; fi
if readelf -d worker | grep -q libfoo; then ok worker_mit_bibliothek; else nok worker_mit_bibliothek "kein DT_NEEDED"; fi
rm -f marke
timeout 30 ./eltern > lauf.log 2>&1 & P=$!
wait $P; RC=$?
if [ $RC = 0 ] && grep -q 'eltern lebt' lauf.log; then ok lauf; else nok lauf "rc $RC $(head -3 lauf.log)"; fi
if [ -s marke ] && [ "$(cat marke)" != "$P" ]; then ok konstruktor_nur_im_worker; else nok konstruktor_nur_im_worker "marke $(cat marke 2>/dev/null)"; fi
# Negativfaelle
schlecht() { local n="$1" text="$2"; shift 2
  if baue eltern --capability-profile=strict "$@" || [ -e eltern ] || ! grep -aqF -- "$text" eltern.log
  then nok "$n" "$(grep -a 'error\|CDC' eltern.log | head -4)"; else ok "$n"; fi; }
schlecht ohne_policy "CDC005: process.exec"
printf 'worker %s sha256=%s owner=w\n' "$TMP/worker" "$SHAL" > falsch
schlecht falscher_hash "CDC005: process.exec" --flow-trust=falsch
printf 'worker %s sha256=%s owner=w\n' "$TMP/libfoo.so" "$SHAL" > anderer
schlecht anderer_pfad "CDC005: process.exec" --flow-trust=anderer
printf 'worker worker sha256=%s owner=w\n' "$SHAW" > relativ
schlecht relativer_pfad "LYX-IFC-015" --flow-trust=relativ
cp eltern.lyx ganz.lyx
sed -i 's|process.exec(path: "[^"]*")|process.exec|' eltern.lyx
schlecht ohne_pfad "CDC005: process.exec" --flow-trust=epol
sed 's|fs.read, fs.write\]|fs.read, fs.write, fs.exec]|' ganz.lyx > eltern.lyx
schlecht mit_fs_exec "CDC005: process.exec" --flow-trust=epol
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
