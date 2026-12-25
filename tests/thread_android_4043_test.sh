#!/usr/bin/env bash
# #4043 -- std.thread auf Android startete per clone() ohne eigenen TLS:
# pthread_self() im neuen Thread war das des Hauptthreads, bionics gettid()
# falsch. Jetzt pthread_create aus "libc.so".
# Die Pruefung am Erzeugnis laeuft immer; der Lauf braucht NDK und ein
# Geraet/Emulator an adb (ADB_SERIAL waehlt eines aus) und meldet sonst SKIP.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT

# "libc.so.6" im Quelltext der Anwendung: der Compiler bindet es als libc.so
cat > "$TMP/so.lyx" <<'LYX'
unit so;
import std.thread;
@cap(system.unsafe.format_string)
extern fn pthread_self(): int64 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn gettid(): int32 link "libc.so";
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so";
@cap(system.unsafe.format_string)
extern fn free(p: int64): void link "libc.so";
var fremd: int64 := 0;
var tidOk: int64 := 0;
var bad: int64 := 0;
fn churn(tag: int64): int64 {
  var i: int64 := 0;
  while (i < 50000) {
    var p: int64 := malloc(48);
    poke64(p + 16, tag);
    if (peek64(p + 16) != tag) { var u: int64 := atomic_fetch_add(@bad, 1); }
    free(p);
    i := i + 1;
  }
  return 0;
}
fn w(a: int64): int64 {
  fremd := pthread_self();
  var t: int32 := gettid();
  tidOk := t as int64 == sys_gettid();
  return churn(a);
}
@export
pub fn lyx_lauf(): int64 {
  var ich: int64 := pthread_self();
  var t: Thread := ThreadCreate(w as int64, 2);
  if (t.handle == 0) { return 1000; }
  var r: int64 := churn(1);
  ThreadJoin(t);
  return (bad == 0) * 100 + (fremd != ich) * 10 + tidOk;
}
LYX
cat > "$TMP/h.c" <<'C'
#include <stdio.h>
#include <dlfcn.h>
int main(int c,char**v){void*h=dlopen(v[1],RTLD_NOW);if(!h){puts(dlerror());return 1;}long(*f)(void)=(long(*)(void))dlsym(h,"lyx_lauf");if(!f){puts("kein Symbol");return 1;}printf("%ld\n",f());return 0;}
C

for a in x86_64 arm64; do
  if ! "$LYXC" --std-path=. --target=android-$a --shared "$TMP/so.lyx" -o "$TMP/$a.so" > "$TMP/$a.log" 2>&1; then
    nok "$a uebersetzt nicht: $(grep -im1 error "$TMP/$a.log")"; continue
  fi
  n=$(readelf -d "$TMP/$a.so" | grep NEEDED)
  { [ "$(echo "$n" | wc -l)" = 1 ] && echo "$n" | grep -q '\[libc\.so\]'; } && ok "$a: NEEDED nur libc.so" || nok "$a: NEEDED: $n"
  readelf --dyn-syms -W "$TMP/$a.so" | grep -q 'UND pthread_create' && ok "$a: pthread_create gebunden" || nok "$a: pthread_create fehlt"
done

NDK=$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin 2>/dev/null | tail -1)
A="${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools/adb"; [ -x "$A" ] || A=adb
ADB=("$A"); [ -n "${ADB_SERIAL:-}" ] && ADB+=(-s "$ADB_SERIAL")
if [ -z "$NDK" ] || ! timeout 20 "${ADB[@]}" shell true >/dev/null 2>&1; then
  echo "SKIP Lauf (NDK oder Android-Geraet fehlt)"
else
  abis=$("${ADB[@]}" shell getprop ro.product.cpu.abilist)
  D=/data/local/tmp/lyx4043.$$
  for a in x86_64 arm64; do
    case "$a" in x86_64) abi=x86_64; cc=x86_64-linux-android36-clang ;; arm64) abi=arm64-v8a; cc=aarch64-linux-android36-clang ;; esac
    case ",$abis," in *",$abi,"*) ;; *) echo "SKIP Lauf $a (Geraet kann $abi nicht)"; continue ;; esac
    [ -f "$TMP/$a.so" ] || continue
    "$NDK/$cc" "$TMP/h.c" -o "$TMP/h.$a" -ldl || { nok "$a: Wirt uebersetzt nicht"; continue; }
    "${ADB[@]}" shell mkdir -p $D >/dev/null
    "${ADB[@]}" push "$TMP/h.$a" "$TMP/$a.so" $D/ >/dev/null 2>&1
    ist=$(timeout 200 "${ADB[@]}" shell "cd $D && chmod +x h.$a && ./h.$a ./$a.so" 2>&1 | tr -d '\r')
    # 100 Heap heil, 10 eigener pthread_self, 1 bionics gettid stimmt
    [ "$ist" = 111 ] && ok "$a Lauf: 111" || nok "$a Lauf: '$ist' statt 111"
  done
  "${ADB[@]}" shell "rm -f $D/*; rmdir $D" >/dev/null 2>&1
fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
