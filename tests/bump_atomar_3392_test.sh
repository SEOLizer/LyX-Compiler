#!/bin/bash
# tests/bump_atomar_3392_test.sh -- #3392: die String-Bump-Arena (emitBumpAlloc auf
# arm64, rv_bumpAlloc auf riscv64; StrConcat, StrSub, IntToStr, FloatToStr) ist
# nebenlaeufigkeitsfest, und lyxos bekommt die atomare Struct-Arena
# (_arenaAlloc3090).
#
# Vorher las und schrieb der Bump-Block Zeiger und Ende ungeschuetzt: zwei Threads
# bekamen dieselbe Stelle, rund 40 % der Verkettungen eines 4-Thread-Laufs waren
# falsch (gemessen unter qemu, beide Ziele). Gemessen wird die WIRKUNG:
#  * 4 Threads x 1000 Verkettungen/Teilstrings, Inhalt gegen eine zweite Rechnung
#    geprueft, 25 von 25 Laeufen unter qemu fehlerfrei (arm64, riscv64);
#  * Bytemuster am Erzeugnis, dass die Ein-Befehl-Folge LDAXR/STLXR (arm64) bzw.
#    LR/SC (riscv64) im Bump-Weg steht und ein Programm OHNE Strings sie nicht
#    traegt; lyxos: ein Struct-Local zieht `lock cmpxchg` nach, ein Programm ohne
#    nicht.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null
bau() { local q="$1" t="$2" o="$3"; shift 3; "$LYXC" --std-path=. "$q" --target="$t" -o "$o" "$@" > "$o.log" 2>&1; }
hexstrom() { od -An -v -tx1 "$1" | tr -d ' \n'; }
worte() { od -An -v -tx4 -w4 "$1" | tr -d ' '; }

cat > "$T/str.lyx" <<'EOL'
import std.io;
import std.alloc;
import std.thread;

con NT: int64 := 4;
con NI: int64 := 1000;

var tor: int64 := 0;
var fehler: int64 := 0;

fn arbeiter(idx: int64): int64 {
  while (atomic_load(@tor) == 0) { cpu_pause(); }
  var i: int64 := 0;
  while (i < NI) {
    var a: pchar := IntToStr(idx * 100000 + i);
    var s: pchar := StrConcat("t"c, a);
    s := StrConcat(s, "-end"c);
    var w: pchar := IntToStr(idx * 100000 + i);
    var e: pchar := StrConcat(StrConcat("t"c, w), "-end"c);
    if StrEquals(s, e) == 0 { var o: int64 := atomic_fetch_add(@fehler, 1); }
    if StrEquals(StrSub(s, 1, 2), StrSub(e, 1, 2)) == 0 { var o2: int64 := atomic_fetch_add(@fehler, 1); }
    i := i + 1;
  }
  return 0;
}

fn main(): int64 {
  var t0: Thread := ThreadCreate(arbeiter as int64, 0);
  var t1: Thread := ThreadCreate(arbeiter as int64, 1);
  var t2: Thread := ThreadCreate(arbeiter as int64, 2);
  var t3: Thread := ThreadCreate(arbeiter as int64, 3);
  var o: int64 := atomic_store(@tor, 1);
  ThreadJoin(t0); ThreadJoin(t1); ThreadJoin(t2); ThreadJoin(t3);
  var fz: int64 := atomic_load(@fehler);
  PrintStr("fehler="); PrintLn(fz);
  if fz != 0 { return 1; }
  return 0;
}
EOL
printf 'fn main(): int64 { return 0; }\n' > "$T/leer.lyx"

laufe() {  # $1 Ziel, $2 Emulator
  local tz="$1" q="$2" k bad=0
  if [ -z "$q" ]; then nok "$tz: kein Emulator gefunden (qemu-user)"; return; fi
  bau "$T/str.lyx" "$tz" "$T/s_$tz" || { nok "$tz: str.lyx uebersetzt nicht" "$(grep -i error "$T/s_$tz.log" | head -1)"; return; }
  for k in $(seq 25); do
    out=$(timeout 60 "$q" "$T/s_$tz" 2>&1 | tail -1)
    [ "$out" = "fehler=0" ] || { bad=$((bad+1)); echo "  Lauf $k: $out"; }
  done
  if [ "$bad" -eq 0 ]; then ok "$tz: 4 Threads x 1000 Verkettungen, 25 von 25 sauber"; else nok "$tz: $bad von 25 Laeufen mit falschem Inhalt"; fi
}
laufe arm64 "$QEMU_ARM64"
laufe riscv64 "$QEMU_RISCV64"

# Bytemuster: arm64 LDAXR x0,[x16] (c85ffe00) + STLXR w4,x3,[x16] (c804fe03); riscv64 lr.d.aqrl a4,(t2) / sc.d.aqrl a5,a3,(t2)
bau "$T/leer.lyx" arm64 "$T/l_a" ; bau "$T/leer.lyx" riscv64 "$T/l_r"
for w in c85ffe00 c804fe03; do
  worte "$T/s_arm64" | grep -qx "$w" && ok "arm64: Wort $w im Bump-Weg" || nok "arm64: Wort $w fehlt"
  worte "$T/l_a" | grep -qx "$w" && nok "arm64: Leerprogramm traegt $w (blind)" || ok "arm64: ohne Strings kein $w"
done
for w in 1603b72f 1ed3b7af; do   # lr.d.aqrl a4,(t2) ; sc.d.aqrl a5,a3,(t2)
  worte "$T/s_riscv64" | grep -qx "$w" && ok "riscv64: Wort $w im Bump-Weg" || nok "riscv64: Wort $w fehlt"
  worte "$T/l_r" | grep -qx "$w" && nok "riscv64: Leerprogramm traegt $w (blind)" || ok "riscv64: ohne Strings kein $w"
done

# lyxos: Struct-Local -> atomare Arena (lock cmpxchg = f0480fb111)
cat > "$T/ly.lyx" <<'EOL'
type P = struct { a: int64; b: int64; };
fn f(p: P): int64 { return p.a + p.b; }
fn main(): int64 {
  var q: P;
  q.a := 3; q.b := 4;
  return f(q);
}
EOL
if bau "$T/ly.lyx" lyxos "$T/ly.lbf" && bau "$T/leer.lyx" lyxos "$T/leer.lbf"; then
  a=$(hexstrom "$T/ly.lbf" | grep -o f0480fb111 | wc -l); b=$(hexstrom "$T/leer.lbf" | grep -o f0480fb111 | wc -l)
  [ "$a" -gt "$b" ] && ok "lyxos: Struct-Arena atomar (lock cmpxchg $b -> $a)" || nok "lyxos: kein lock cmpxchg im Struct-Weg ($b -> $a)"
else nok "lyxos: Uebersetzung schlug fehl"; fi

echo "=== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
