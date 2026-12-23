#!/usr/bin/env bash
# #4009, #4010 -- Fremdthreads und C-Bibliotheken neben std.alloc / std.thread.
#
# #4009: ein per pthread_create gestarteter Thread meldet sich nicht beim
#        Allokator an; in dynamisch gelinkten Programmen ist der Pool deshalb
#        von Anfang an gesperrt (vorher: 3 von 3 SIGSEGV).
# #4010: ThreadCreate startete per clone() ohne eigenen TLS; malloc aus zwei
#        Threads zerstoerte den Heap (vorher: 5 von 5 Abbruch). Dynamische
#        Programme gehen jetzt ueber pthread_create, statische bleiben statisch.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
LYXC_ROH="$(realpath "$LYXC")"   # fuer die Laeufe aus einem anderen Verzeichnis
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/fremd.lyx" <<'EOF'
import std.alloc;
@cap(system.unsafe.format_string)
extern fn pthread_create(t: int64, attr: int64, start: int64, arg: int64): int32 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn pthread_join(t: int64, ret: int64): int32 link "libc.so.6";
var bad: int64 := 0;
fn worker(id: int64): int64 {
    var i: int64 := 0;
    while (i < 100000) {
        var p: int64 := alloc(64);
        poke64(p, id);
        var k: int64 := 0;
        while (k < 20) { k := k + 1; }
        if (peek64(p) != id) { atomic_fetch_add(@bad, 1); }
        free(p, 64);
        i := i + 1;
    }
    return 0;
}
fn main(): int64 {
    var t: int64 := alloc(64);
    var i: int64 := 0;
    while (i < 8) { if (pthread_create(t + i*8, 0, worker, i + 1) as int64 != 0) { return 2; } i := i + 1; }
    i := 0;
    while (i < 8) { pthread_join(peek64(t + i*8), 0); i := i + 1; }
    PrintStr("corrupted="); PrintInt(bad); PrintLn("");
    return 0;
}
EOF
cat > "$TMP/libc.lyx" <<'EOF'
import std.thread;
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn free(p: int64): void link "libc.so.6";

var _bad: int64 := 0;

fn churn(tag: int64): int64 {
  var i: int64 := 0;
  while (i < 200000) {
    var p: int64 := malloc(48);
    poke64(p + 16, tag);
    poke64(p + 24, i);
    if (peek64(p + 16) != tag || peek64(p + 24) != i) { var u: int64 := atomic_fetch_add(@_bad, 1); }
    free(p);
    i := i + 1;
  }
  return 0;
}

pub fn main(): int64 {
  var t: Thread := ThreadCreate(churn as int64, 2);
  var r: int64 := churn(1);
  ThreadJoin(t);
  PrintStr("corrupted="); PrintInt(_bad); PrintStr("\n");
  return 0;
}
EOF
cat > "$TMP/leben.lyx" <<'EOF'
import std.thread;
import std.alloc;
@cap(system.unsafe.format_string)
extern fn getpid(): int32 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so.6";
var summe: int64 := 0;
var tor: int64 := 0;
fn w(a: int64): int64 {
  var k: int64 := TLSGetValue(1);
  var r: int64 := TLSSetValue(1, a);
  var p: int64 := malloc(100);
  var u: int64 := atomic_fetch_add(@summe, TLSGetValue(1) + k);
  return 0;
}
fn raus(a: int64): int64 { pthread_exit(0); return 0; }
fn warte(a: int64): int64 { while (atomic_load(@tor) == 0) { } return 0; }
fn main(): int64 {
  var pid: int32 := getpid();
  var key: int64 := TLSKeyCreate();
  var i: int64 := 1;
  while (i <= 200) {
    var t: Thread := ThreadCreate(w as int64, i);
    if (t.handle == 0) { PrintLn("FAIL create"); return 1; }
    ThreadJoin(t); ThreadJoin(t);
    i := i + 1;
  }
  PrintStr("summe="); PrintInt(summe); PrintLn("");
  var x: Thread := ThreadCreate(warte as int64, 0);
  PrintStr("laeuft="); PrintInt(ThreadIsRunning(x)); PrintLn("");
  var u: int64 := atomic_store(@tor, 1);
  ThreadJoin(x);
  PrintStr("danach="); PrintInt(ThreadIsRunning(x)); PrintLn("");
  var e: Thread := ThreadCreate(raus as int64, 0);
  var n: int64 := 0;
  while (ThreadIsRunning(e) == 1 && n < 1000000000) { n := n + 1; }
  PrintStr("exit_laeuft="); PrintInt(ThreadIsRunning(e)); PrintLn("");
  ThreadJoin(e);
  var s: Thread := ThreadCreateMitStack(w as int64, 1000, 8192);
  PrintStr("klein="); PrintInt(s.handle != 0); PrintLn("");
  ThreadJoin(s);
  return 0;
}
EOF
cat > "$TMP/cap.lyx" <<'EOF'
@capabilities([process.fork])
unit cap;
import std.thread;
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so.6";
var s: int64 := 0;
fn w(a: int64): int64 { var p: int64 := malloc(64); var u: int64 := atomic_fetch_add(@s, a); return 0; }
fn main(): int64 {
  var p: int64 := malloc(8);
  var t: Thread := ThreadCreate(w as int64, 7);
  if (t.handle == 0) { PrintLn("FAIL create"); return 1; }
  ThreadJoin(t);
  PrintStr("s="); PrintInt(s); PrintLn("");
  return 0;
}
EOF
cat > "$TMP/capx.lyx" <<'EOF'
@capabilities([process.fork])
unit capx;
import std.thread;
@cap(system.unsafe.format_string)
// bekannter, harmloser Name: unbekannte Symbole schalten in den Compat-Modus (ohne seccomp)
extern fn time(prot: int64): int64 link "libprobe.so";
fn main(): int64 {
  PrintStr("rw="); PrintInt(time(3)); PrintLn("");
  var r: int64 := time(5);
  PrintLn("AUSFUEHRBAR");
  return 0;
}
EOF
cat > "$TMP/capstat.lyx" <<'EOF'
@capabilities([process.fork])
unit capstat;
import std.thread;
var s: int64 := 0;
fn w(a: int64): int64 { var u: int64 := atomic_fetch_add(@s, a); return 0; }
fn main(): int64 {
  var t: Thread := ThreadCreate(w as int64, 7);
  if (t.handle == 0) { PrintLn("FAIL create"); return 1; }
  ThreadJoin(t);
  PrintStr("s="); PrintInt(s); PrintLn("");
  return 0;
}
EOF
cat > "$TMP/statisch.lyx" <<'EOF'
import std.thread;
import std.alloc;
fn w(a: int64): int64 { return 0; }
fn main(): int64 {
  PrintStr("vor="); PrintInt(AllocNebenlaeufigZahl()); PrintLn("");
  var t: Thread := ThreadCreate(w as int64, 1);
  ThreadJoin(t);
  PrintStr("thrdyn="); PrintInt(_thrDyn); PrintLn("");
  return 0;
}
EOF
cat > "$TMP/so.lyx" <<'EOF'
unit so;
import std.thread;
import std.alloc;
var n: int64 := 0;
fn w(a: int64): int64 { var u: int64 := atomic_fetch_add(@n, a); return 0; }
@export
fn lyx_lauf(): int64 { var t: Thread := ThreadCreate(w as int64, 5); ThreadJoin(t); return n * 100 + AllocNebenlaeufigZahl(); }
EOF

# $1 = Name, $2 = erwartete Ausgabe (Zeilen mit | getrennt), $3 = dynamisch (0/1)
# grosse Bloecke im Thread: die libc kuerzt ihre Arena (openat overcommit_memory)
cat > "$TMP/caparena.lyx" <<'EOF'
@capabilities([process.fork])
unit caparena;
import std.thread;
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn free(p: int64): void link "libc.so.6";
var s: int64 := 0;
fn w(a: int64): int64 {
  var tab: int64 := malloc(8 * 2000);
  var i: int64 := 0;
  while (i < 2000) { poke64(tab + i * 8, malloc(100000)); i := i + 1; }
  while (i > 0) { i := i - 1; free(peek64(tab + i * 8)); }
  var u: int64 := atomic_fetch_add(@s, a);
  return 0;
}
fn main(): int64 {
  var t: Thread := ThreadCreate(w as int64, 7);
  if (t.handle == 0) { PrintLn("FAIL create"); return 1; }
  ThreadJoin(t);
  PrintStr("s="); PrintInt(s); PrintLn("");
  return 0;
}
EOF
# Gegenseite: gewoehnliches Oeffnen bleibt unter process.fork allein toedlich
cat > "$TMP/capopen.lyx" <<'EOF'
@capabilities([process.fork])
unit capopen;
import std.thread;
fn main(): int64 {
  PrintLn("vor");
  var fd: int64 := open("/etc/hostname"c, 0, 0);
  PrintLn("OFFEN");
  return 0;
}
EOF
pruefe() {
  local n="$1" soll="$2" dyn="$3" z ziel q ist interp
  for ziel in x86_64 arm64 riscv64; do
    q=""; z=""
    case "$ziel" in
      arm64)   command -v qemu-aarch64 >/dev/null && [ -d /usr/aarch64-linux-gnu ] || { echo "SKIP $n $ziel"; continue; }
               q="qemu-aarch64 -L /usr/aarch64-linux-gnu"; z="--target=arm64" ;;
      riscv64) command -v qemu-riscv64 >/dev/null && [ -d /usr/riscv64-linux-gnu ] || { echo "SKIP $n $ziel"; continue; }
               q="qemu-riscv64 -L /usr/riscv64-linux-gnu"; z="--target=riscv64" ;;
    esac
    # seccomp (@capabilities) gibt es nur auf x86-64
    case "$n" in cap*) [ "$ziel" = x86_64 ] || continue ;; esac
    if ! "$LYXC" --std-path=. $z "$TMP/$n.lyx" -o "$TMP/$n.$ziel" > "$TMP/$n.$ziel.log" 2>&1; then
      nok "$n $ziel uebersetzt nicht: $(grep -i error "$TMP/$n.$ziel.log" | head -1)"; continue
    fi
    interp=$(readelf -l "$TMP/$n.$ziel" 2>/dev/null | grep -c INTERP)
    [ "$interp" = "$dyn" ] && ok "$n $ziel: dynamisch=$dyn" || nok "$n $ziel: PT_INTERP=$interp, erwartet $dyn"
    ist=$(timeout 120 $q "$TMP/$n.$ziel" 2>&1 | tr '\n' '|')
    [ "$ist" = "$soll" ] && ok "$n $ziel: $soll" || nok "$n $ziel: '$ist' statt '$soll'"
  done
}

pruefe fremd    'corrupted=0|' 1
pruefe libc     'corrupted=0|' 1
pruefe leben    'summe=20100|laeuft=1|danach=0|exit_laeuft=0|klein=1|' 1
pruefe cap      's=7|' 1
# Gegenseite: process.fork allein macht keinen Speicher ausfuehrbar (rc 159 = SIGSYS)
printf '#include <sys/mman.h>\nlong time(long prot){static char*p;if(!p)p=mmap(0,4096,3,34,-1,0);return mprotect(p,4096,prot);}\n' > "$TMP/probe.c"
if ! command -v gcc >/dev/null; then echo "SKIP cap: mprotect (gcc fehlt)"
elif gcc -fno-builtin -shared -fPIC -o "$TMP/libprobe.so" "$TMP/probe.c" \
    && "$LYXC" --std-path=. "$TMP/capx.lyx" -o "$TMP/capx" > "$TMP/capx.log" 2>&1; then
  ist=$(LD_LIBRARY_PATH="$TMP" LD_PRELOAD="$TMP/libprobe.so" timeout 30 "$TMP/capx" 2>&1); rc=$?   # time: vor die libc
  [ "$rc" = 159 ] && [ "$ist" = rw=0 ] && ok "cap: mprotect(EXEC) bleibt verboten" || nok "cap: mprotect(EXEC) rc=$rc '$ist'"
else nok "capx uebersetzt nicht: $(grep -i error "$TMP/capx.log" | head -1)"; fi
pruefe capstat  's=7|' 0
pruefe caparena 's=7|' 1
if "$LYXC" --std-path=. "$TMP/capopen.lyx" -o "$TMP/capopen" > "$TMP/capopen.log" 2>&1; then
  ist=$(timeout 30 "$TMP/capopen" 2>&1); rc=$?
  [ "$rc" = 159 ] && [ "$ist" = vor ] && ok "cap: open bleibt verboten" || nok "cap: open rc=$rc '$ist'"
else nok "capopen uebersetzt nicht: $(grep -i error "$TMP/capopen.log" | head -1)"; fi
# Gegenseite: ohne extern bleibt alles statisch, schlossfrei und beim clone-Weg
pruefe statisch 'vor=0|thrdyn=0|' 0

# --shared: der Wirt (C) bringt seine Threads und seine libc mit
if command -v gcc >/dev/null; then
  printf '#include <stdio.h>\n#include <dlfcn.h>\nint main(int c,char**v){void*h=dlopen(v[1],RTLD_NOW);if(!h){puts(dlerror());return 1;}long(*f)(void)=(long(*)(void))dlsym(h,"lyx_lauf");printf("%%ld\\n",f());return 0;}\n' > "$TMP/h.c"
  if gcc -o "$TMP/h" "$TMP/h.c" -ldl && "$LYXC" --std-path=. --shared "$TMP/so.lyx" -o "$TMP/libso.so" > "$TMP/so.log" 2>&1; then
    # 5 aus dem Thread, 2 = Allokator von Anfang an gesperrt + eine Anmeldung
    ist=$(timeout 30 "$TMP/h" "$TMP/libso.so" 2>&1)
    [ "$ist" = 502 ] && ok "shared: 502" || nok "shared: '$ist' statt 502"
  else nok "shared uebersetzt nicht: $(grep -i error "$TMP/so.log" | head -1)"; fi
else echo "SKIP shared (gcc fehlt)"; fi

# Vorkompilierte Units statt Quellen: x86 (Abbild) und IR
for ziel in x86_64 arm64 riscv64; do
  q=""; z="--with-objcode"
  case "$ziel" in
    arm64)   command -v qemu-aarch64 >/dev/null && [ -d /usr/aarch64-linux-gnu ] || { echo "SKIP lyu $ziel"; continue; }
             q="qemu-aarch64 -L /usr/aarch64-linux-gnu"; z="--target=arm64" ;;
    riscv64) command -v qemu-riscv64 >/dev/null && [ -d /usr/riscv64-linux-gnu ] || { echo "SKIP lyu $ziel"; continue; }
             q="qemu-riscv64 -L /usr/riscv64-linux-gnu"; z="--target=riscv64" ;;
  esac
  d="$TMP/lyu-$ziel"; mkdir -p "$d"; cp -r std "$d/"; cp "$TMP/libc.lyx" "$TMP/statisch.lyx" "$TMP/leben.lyx" "$d/"
  lc="$LYXC_ROH"
  ( cd "$d" && "$lc" --std-path="$d" $z --compile-unit std/alloc.lyx -o std/alloc.lyu >a.log 2>&1 \
      && "$lc" --std-path="$d" $z --compile-unit std/thread.lyx -o std/thread.lyu >t.log 2>&1 \
      && mv std/alloc.lyx a.weg && mv std/thread.lyx t.weg ) || { nok "lyu $ziel: Units nicht vorkompiliert -- $(cat "$d"/[at].log | grep -im1 error)"; continue; }
  [ "$ziel" = x86_64 ] && z=""
  for p in libc:1:'corrupted=0|' leben:1:'summe=20100|laeuft=1|danach=0|exit_laeuft=0|klein=1|' statisch:0:'vor=0|thrdyn=0|'; do
    IFS=: read -r n dyn soll <<< "$p"
    if ! ( cd "$d" && "$lc" --std-path="$d" $z $n.lyx -o $n >$n.log 2>&1 ); then nok "lyu $ziel $n: $(grep -i error "$d/$n.log" | head -1)"; continue; fi
    interp=$(readelf -l "$d/$n" 2>/dev/null | grep -c INTERP)
    ist=$(timeout 120 $q "$d/$n" 2>&1 | tr '\n' '|')
    [ "$interp:$ist" = "$dyn:$soll" ] && ok "lyu $ziel $n" || nok "lyu $ziel $n: INTERP=$interp '$ist'"
  done
done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
