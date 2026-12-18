#!/usr/bin/env bash
# tests/futex_3480_test.sh -- #3480: futex-Builtins auf Linux (x86, arm64, riscv64).
#   A. Wirkung: Futex2Requeue weckt nr_wake und haengt nr_requeue um (drei
#      wartende Faeden), falscher Vergleichswert -11; sys_futex_wait mit
#      abgelaufener Zeitgrenze -110. Vorher arm64/riscv64: -22 und Haenger.
#   B. Falsche Stelligkeit ist ein Uebersetzungsfehler.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/rq.lyx" <<'LYX'
import std.thread;
import std.io;
fn warter(arg: int64): int64 {
  var f: int64 := arg;
  Futex2Wait(f, 7, FUTEX2_SIZE_U32 | FUTEX2_PRIVATE);
  var o: int64 := atomic_load(f + 128); while atomic_cas(f + 128, o, o + 1) != o { o := atomic_load(f + 128); }
  return 0;
}
fn p(x: int64) { PrintStr(IntToStr(x)); PrintStr(" "); }
fn main(): int64 {
  var fl: int64 := FUTEX2_SIZE_U32 | FUTEX2_PRIVATE;
  var f: int64 := mmap(0, 4096, 3, 34, -1, 0);
  var g: int64 := f + 64;
  var nap: int64 := f + 256;
  poke64(nap, 0); poke64(nap + 8, 500000000);
  poke32(f, 7);
  var t: Thread[3];
  var i: int64 := 0;
  while i < 3 { t[i] := ThreadCreate(warter as int64, f); i := i + 1; }
  nanosleep(nap, 0);
  p(Futex2Requeue(f, g, fl, 8, 1, 2));   // falscher Vergleichswert: -11, niemand bewegt
  p(Futex2Requeue(f, g, fl, 7, 1, 2));   // 1 geweckt + 2 umgehaengt = 3
  nanosleep(nap, 0);
  p(peek32(f + 128));                    // genau einer lief weiter
  p(Futex2Wake(f, 10, fl));              // auf f wartet niemand mehr
  p(Futex2Wake(g, 10, fl));              // die zwei umgehaengten
  i := 0;
  while i < 3 { ThreadJoin(t[i]); i := i + 1; }
  p(peek32(f + 128));
  // Zeitgrenze (absolut, CLOCK_MONOTONIC 0s+1ns, laengst vorbei): -110
  var ts: int64 := mmap(0, 4096, 3, 34, -1, 0);
  poke64(ts, 0); poke64(ts + 8, 1);
  p(sys_futex_wait(f, 7, FUTEX_BITSET_MATCH_ANY, fl, ts, FUTEX2_CLOCK_MONOTONIC));
  PrintStr("\n");
  return 0;
}
LYX
n=0
for a in "sys_futex_requeue(f, f, 1)" "sys_futex_requeue(f, 0, 1, 1, 1)" "sys_futex_wake(f, 1)" "sys_futex_wait(f, 1)" "sys_futex_waitv(f, 1, 0, 0, 0, 0)"; do
  n=$((n+1))
  printf 'fn main(): int64 {\n  var f: int64 := mmap(0, 4096, 3, 34, -1, 0);\n  %s;\n  return 0;\n}\n' "$a" > "$TMP/ar$n.lyx"
done
for t in x86 arm64 riscv; do
  case $t in x86) tg=""; run="";; arm64) tg="--target=arm64"; run="$QEMU_ARM64";; riscv) tg="--target=riscv64"; run="$QEMU_RISCV64";; esac
  if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $tg rq.lyx -o "rq_$t" ) >"$TMP/rq_$t.log" 2>&1; then
    aus="$( ( ulimit -v 4000000; timeout 30 $run "$TMP/rq_$t" ) 2>&1 | tr -d '\n')"
    if [ "$aus" = "-11 3 1 0 2 3 -110 " ]; then ok "[$t] requeue/wait = $aus"; else nok "[$t] '$aus' statt '-11 3 1 0 2 3 -110 '"; fi
  else nok "[$t] uebersetzt nicht: $(tail -3 "$TMP/rq_$t.log")"; fi
  i=1
  while [ $i -le $n ]; do
    # waitv auf x86/IR: zu viele Argumente.
    if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $tg ar$i.lyx -o "ar_$t" ) >"$TMP/ar.log" 2>&1; then
      nok "[$t] ar$i: falsche Stelligkeit uebersetzt"
    elif grep -qE "erwartet|Argument" "$TMP/ar.log"; then ok "[$t] ar$i abgelehnt"
    else nok "[$t] ar$i ohne Meldung: $(tail -2 "$TMP/ar.log")"; fi
    i=$((i+1))
  done
done
echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
