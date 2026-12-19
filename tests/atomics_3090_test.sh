#!/bin/bash
# tests/atomics_3090_test.sh -- #3090, #3179, #3178, #3191, #3341: Atomics, Fences
# und Barrieren auf arm64 und riscv64 (Referenz: docs/atomics.md).
#
# Vorher fehlten atomic_load/store/cas/fetch_add, fence_*, cpu_pause auf arm64
# und riscv64 ganz (std.thread nicht uebersetzbar), mem_barrier/inst_barrier auf
# lyxos, und auf windows-arm64 emittierten sie nichts. Dazu stand im Linux-Zweig
# von arm64 fuer DMB/ISB die BYTEFOLGE statt des Befehlsworts (0xBF3F03D5 statt
# 0xD5033FBF -- ein Load/Store-Paar, kein DMB).
#
# Gemessen wird die WIRKUNG und das BYTEMUSTER, beide Seiten:
#  * Bytemuster am Erzeugnis (Befehlswoerter, little-endian), und dass ein
#    Programm OHNE den Aufruf das Muster nicht traegt;
#  * Mit +lse die Ein-Befehl-Formen und NICHT die LL/SC-Schleife, ohne +lse
#    umgekehrt;
#  * Differenztest gegen x86-64: dasselbe Programm (alte Werte von fetch_add,
#    cas -- Erfolg und Misserfolg --, store, load) muss unter qemu dieselbe
#    Ausgabe liefern wie nativ;
#  * echte Nebenlaeufigkeit: vier std.thread-Threads x 100000 fetch_add UND
#    Mutex-geschuetzter Zaehler == 400000 (ein Invariantentest deckte nichts auf).
#    Dazu gehoert die Argumentfolge von sys_clone (generische ABI vertauscht
#    tls und ctid): ohne sie haengt ThreadJoin auf arm64/riscv64 fuer immer.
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

# Befehlswoerter (32 Bit je Zeile) bzw. Hex-Strom des Erzeugnisses
worte() { od -An -v -tx4 -w4 "$1" | tr -d ' '; }
hexstrom() { od -An -v -tx1 "$1" | tr -d ' \n'; }
hat() { worte "$1" | grep -qx "$2"; }

# Programm mit EINEM Aufruf bzw. ohne
prog() {   # $1 = Datei, $2 = Rumpf
  printf 'var z: int64 := 0;\nfn main(): int64 {\n  var x: int64 := 0;\n  %s\n  return 0;\n}\n' "$2" > "$1"
}
bau() {    # $1 = Quelle, $2 = Ziel, $3 = Ausgabe, weitere = Flags
  local q="$1" t="$2" o="$3"; shift 3
  "$LYXC" --std-path=. "$q" --target="$t" -o "$o" "$@" > "$o.log" 2>&1
}

prog "$T/leer.lyx" ""
bau "$T/leer.lyx" arm64 "$T/leer_a64"; bau "$T/leer.lyx" riscv64 "$T/leer_rv"
bau "$T/leer.lyx" windows-arm64 "$T/leer_wa.exe"

# --- arm64 + windows-arm64: Barrieren, Pause, Fences ------------------------
pruefe_a64() {   # $1 = Name, $2 = Rumpf, $3 = Wort
  prog "$T/$1.lyx" "$2"
  local tz
  for tz in arm64 windows-arm64; do
    local out="$T/$1_$tz"; [ "$tz" = windows-arm64 ] && out="$out.exe"
    if ! bau "$T/$1.lyx" "$tz" "$out"; then nok "$1 uebersetzt nicht ($tz)" "$(grep -i error "$out.log" | head -1)"; continue; fi
    local leer="$T/leer_a64"; [ "$tz" = windows-arm64 ] && leer="$T/leer_wa.exe"
    if hat "$out" "$3"; then ok "$1 $tz: Wort $3 im Erzeugnis"; else nok "$1 $tz: Wort $3 fehlt"; fi
    if hat "$leer" "$3"; then nok "$1 $tz: Programm OHNE Aufruf traegt $3 (Test blind)"; else ok "$1 $tz: ohne Aufruf kein $3"; fi
  done
}
pruefe_a64 mem_barrier  "mem_barrier();"  d5033fbf
pruefe_a64 inst_barrier "inst_barrier();" d5033fdf
pruefe_a64 f_sfence     "fence_sfence();" d5033abf
pruefe_a64 f_lfence     "fence_lfence();" d5033dbf
pruefe_a64 f_mfence     "fence_mfence();" d5033fbf
pruefe_a64 cpu_pause    "cpu_pause();"    d503203f
# der alte, byte-vertauschte Wert darf nirgends stehen
prog "$T/mb.lyx" "mem_barrier(); inst_barrier();"
bau "$T/mb.lyx" arm64 "$T/mb_a64" && { if hat "$T/mb_a64" bf3f03d5 || hat "$T/mb_a64" df3f03d5; then nok "arm64: byte-vertauschtes DMB/ISB-Wort (#3341)"; else ok "arm64: kein byte-vertauschtes DMB/ISB-Wort"; fi; }

# --- arm64: Atomics, LL/SC gegen LSE ----------------------------------------
atom_a64() {   # $1 Name, $2 Rumpf, $3 LL/SC-Worte (Leerzeichen), $4 LSE-Wort
  prog "$T/$1.lyx" "$2"
  bau "$T/$1.lyx" arm64 "$T/$1_ll" || { nok "$1 arm64 uebersetzt nicht" "$(grep -i error "$T/$1_ll.log" | head -1)"; return; }
  bau "$T/$1.lyx" arm64 "$T/$1_lse" --target-cpu=+lse || { nok "$1 arm64 +lse uebersetzt nicht"; return; }
  local w
  for w in $3; do
    if hat "$T/$1_ll" "$w"; then ok "$1 LL/SC: $w"; else nok "$1 LL/SC: $w fehlt"; fi
    if hat "$T/$1_lse" "$w"; then nok "$1 +lse: LL/SC-Wort $w steht trotzdem"; else ok "$1 +lse: kein $w"; fi
    if hat "$T/leer_a64" "$w"; then nok "$1: Leerprogramm traegt $w (Test blind)"; fi
  done
  if [ -n "$4" ]; then
    if hat "$T/$1_lse" "$4"; then ok "$1 +lse: $4"; else nok "$1 +lse: $4 fehlt"; fi
    if hat "$T/$1_ll" "$4"; then nok "$1 ohne +lse: LSE-Wort $4 (SIGILL auf Kernen ohne LSE)"; else ok "$1 ohne +lse: kein $4"; fi
  fi
}
atom_a64 a_fadd  "x := atomic_fetch_add(@z, 1);"   "c85ffc20 c804fc23 35ffffa4" f8e20020
atom_a64 a_store "x := atomic_store(@z, 7);"       "c85ffc20 c804fc22 35ffffc4" f8e28020
atom_a64 a_cas   "x := atomic_cas(@z, 1, 2);"      "c85ffc20 c804fc23 eb02001f 54000061 35ffff84 d5033f5f" c8e0fc23
prog "$T/a_load.lyx" "x := atomic_load(@z);"
if bau "$T/a_load.lyx" arm64 "$T/a_load_a"; then
  if hat "$T/a_load_a" c8dffc20; then ok "atomic_load: LDAR"; else nok "atomic_load: LDAR fehlt"; fi
  if hat "$T/leer_a64" c8dffc20; then nok "Leerprogramm traegt LDAR (blind)"; fi
else nok "atomic_load arm64 uebersetzt nicht"; fi

# --- riscv64 ----------------------------------------------------------------
pruefe_rv() {   # $1 Name, $2 Rumpf, $3.. Worte
  local n="$1" r="$2"; shift 2
  prog "$T/$n.lyx" "$r"
  if ! bau "$T/$n.lyx" riscv64 "$T/${n}_rv"; then nok "$n riscv64 uebersetzt nicht" "$(grep -i error "$T/${n}_rv.log" | head -1)"; return; fi
  local w
  for w in "$@"; do
    if hat "$T/${n}_rv" "$w"; then ok "$n riscv64: $w"; else nok "$n riscv64: $w fehlt"; fi
    if hat "$T/leer_rv" "$w"; then nok "$n: Leerprogramm traegt $w (blind)"; fi
  done
}
pruefe_rv r_mem   "mem_barrier();"   0ff0000f
pruefe_rv r_inst  "inst_barrier();"  0000100f
pruefe_rv r_sf    "fence_sfence();"  0110000f
pruefe_rv r_lf    "fence_lfence();"  0230000f
pruefe_rv r_mf    "fence_mfence();"  0ff0000f
pruefe_rv r_pause "cpu_pause();"     0100000f
pruefe_rv r_fadd  "x := atomic_fetch_add(@z, 1);" 06c5b52f
pruefe_rv r_store "x := atomic_store(@z, 7);"     0ec5b52f
pruefe_rv r_cas   "x := atomic_cas(@z, 1, 2);"    1605b52f 1ed5b72f
pruefe_rv r_load  "x := atomic_load(@z);"         0330000f 0005b503 0230000f

# --- lyxos: mem_barrier/inst_barrier (x86-Bytes MFENCE / LFENCE) -------------
lyxos_anzahl() { hexstrom "$1" | grep -o "$2" | wc -l; }
prog "$T/lx0.lyx" ""; prog "$T/lx1.lyx" "mem_barrier();"; prog "$T/lx2.lyx" "inst_barrier();"
if bau "$T/lx0.lyx" lyxos "$T/lx0.lbf" && bau "$T/lx1.lyx" lyxos "$T/lx1.lbf" && bau "$T/lx2.lyx" lyxos "$T/lx2.lbf"; then
  a0=$(lyxos_anzahl "$T/lx0.lbf" 0faef0); a1=$(lyxos_anzahl "$T/lx1.lbf" 0faef0)
  [ "$a1" -eq $((a0+1)) ] && ok "lyxos mem_barrier: genau ein MFENCE mehr" || nok "lyxos mem_barrier: MFENCE-Zahl $a0 -> $a1"
  b0=$(lyxos_anzahl "$T/lx0.lbf" 0faee8); b2=$(lyxos_anzahl "$T/lx2.lbf" 0faee8)
  [ "$b2" -eq $((b0+1)) ] && ok "lyxos inst_barrier: genau ein LFENCE mehr" || nok "lyxos inst_barrier: LFENCE-Zahl $b0 -> $b2"
else nok "lyxos mem_barrier/inst_barrier uebersetzt nicht"; fi

# --- Differenztest gegen x86-64 und Mehrthreadprobe unter qemu ---------------
cat > "$T/diff.lyx" <<'EOL'
import std.alloc;
fn main(): int64 {
  var p: int64 := alloc(16);
  var x: int64 := 0;
  poke64(p, 5);
  x := atomic_fetch_add(p, 7); PrintLn(x); x := peek64(p); PrintLn(x);
  x := atomic_cas(p, 12, 99); PrintLn(x); x := peek64(p); PrintLn(x);
  x := atomic_cas(p, 1, 2); PrintLn(x); x := peek64(p); PrintLn(x);
  x := atomic_load(p); PrintLn(x);
  x := atomic_store(p, 1234); PrintLn(x); x := peek64(p); PrintLn(x);
  poke64(p, 0 - 3);
  x := atomic_fetch_add(p, 4); PrintLn(x); x := peek64(p); PrintLn(x);
  fence_sfence(); fence_lfence(); fence_mfence(); cpu_pause(); mem_barrier(); inst_barrier();
  return 0;
}
EOL
cat > "$T/thr.lyx" <<'EOL'
import std.io;
import std.alloc;
import std.thread;

con NT: int64 := 4;
con NI: int64 := 100000;

var zaehler: int64 := 0;      // atomic_fetch_add
var mzaehler: int64 := 0;     // unter Mutex, gewoehnlicher Lese-/Schreibzugriff
var mxPtr: int64 := 0;        // Mutex.ptr (ein globaler Struct-Wert traegt auf arm64 nicht)
var tor: int64 := 0;

fn arbeiter(idx: int64): int64 {
  var mx: Mutex;
  mx.ptr := mxPtr;
  mx.owner := 0;
  while (atomic_load(@tor) == 0) { cpu_pause(); }
  var i: int64 := 0;
  var v: int64 := 0;
  while (i < NI) {
    v := atomic_fetch_add(@zaehler, 1);
    MutexLock(mx);
    mzaehler := mzaehler + 1;
    MutexUnlock(mx);
    i := i + 1;
  }
  return 0;
}

fn main(): int64 {
  var mx: Mutex := MutexNew();
  mxPtr := mx.ptr;
  var t0: Thread := ThreadCreate(arbeiter as int64, 0);
  var t1: Thread := ThreadCreate(arbeiter as int64, 1);
  var t2: Thread := ThreadCreate(arbeiter as int64, 2);
  var t3: Thread := ThreadCreate(arbeiter as int64, 3);
  var o: int64 := atomic_store(@tor, 1);
  ThreadJoin(t0); ThreadJoin(t1); ThreadJoin(t2); ThreadJoin(t3);
  var a: int64 := atomic_load(@zaehler);
  var b: int64 := mzaehler;
  PrintStr("fetch_add="); PrintLn(a);
  PrintStr("mutex="); PrintLn(b);
  if (a != NT * NI) { return 1; }
  if (b != NT * NI) { return 2; }
  return 0;
}
EOL
bau "$T/diff.lyx" linux "$T/diff_x86" && "$T/diff_x86" > "$T/diff_x86.txt" 2>&1
if [ "$(wc -l < "$T/diff_x86.txt")" -ne 11 ] || ! grep -qx "12" "$T/diff_x86.txt"; then nok "x86-Referenz unbrauchbar" "$(tr '\n' ' ' < "$T/diff_x86.txt")"; fi
bau "$T/thr.lyx" linux "$T/thr_x86" && { "$T/thr_x86" > "$T/thr_x86.txt" 2>&1; [ "$(tr '\n' ' ' < "$T/thr_x86.txt")" = "fetch_add=400000 mutex=400000 " ] && ok "x86: 4 Threads x 100000 == 400000" || nok "x86: Mehrthreadprobe" "$(cat "$T/thr_x86.txt")"; }

laufe() {   # $1 = Ziel, $2 = Emulator
  local tz="$1" q="$2"
  if [ -z "$q" ]; then nok "$tz: kein Emulator gefunden (qemu-user)"; return; fi
  bau "$T/diff.lyx" "$tz" "$T/diff_$tz" || { nok "$tz: diff.lyx uebersetzt nicht"; return; }
  timeout 60 "$q" "$T/diff_$tz" > "$T/diff_$tz.txt" 2>&1
  if cmp -s "$T/diff_x86.txt" "$T/diff_$tz.txt"; then ok "$tz: Differenztest gleich x86"; else nok "$tz: Differenztest weicht von x86 ab" "$(tr '\n' ' ' < "$T/diff_$tz.txt")"; fi
  bau "$T/thr.lyx" "$tz" "$T/thr_$tz" || { nok "$tz: std.thread uebersetzt nicht" "$(grep -i error "$T/thr_$tz.log" | head -1)"; return; }
  # Fuenfmal: die Verlustquote vor #3090 (Struct-Arena ohne Atomics, ThreadJoin kehrte
  # scheinbar zu frueh zurueck) lag bei 10-40 % je Lauf, ein einzelner Lauf ist blind.
  local k bad=0 rc
  for k in 1 2 3 4 5; do
    timeout 60 "$q" "$T/thr_$tz" > "$T/thr_$tz.txt" 2>&1; rc=$?
    if [ "$rc" -ne 0 ] || [ "$(tr '\n' ' ' < "$T/thr_$tz.txt")" != "fetch_add=400000 mutex=400000 " ]; then bad=$((bad+1)); echo "  Lauf $k rc=$rc: $(tr '\n' ' ' < "$T/thr_$tz.txt")"; fi
  done
  if [ "$bad" -eq 0 ]; then ok "$tz: 4 Threads x 100000 fetch_add + Mutex == 400000 (5 Laeufe)"; else nok "$tz: Mehrthreadprobe, $bad von 5 Laeufen falsch"; fi
}
laufe arm64 "$QEMU_ARM64"
laufe riscv64 "$QEMU_RISCV64"
# arm64 mit LSE: Ein-Befehl-Formen laufen lassen (qemu -cpu max kennt LSE)
if [ -n "$QEMU_ARM64" ]; then
  bau "$T/diff.lyx" arm64 "$T/diff_lse" --target-cpu=+lse && timeout 60 "$QEMU_ARM64" -cpu max "$T/diff_lse" > "$T/diff_lse.txt" 2>&1
  cmp -s "$T/diff_x86.txt" "$T/diff_lse.txt" && ok "arm64 +lse: Differenztest gleich x86" || nok "arm64 +lse: Differenztest"
  bau "$T/thr.lyx" arm64 "$T/thr_lse" --target-cpu=+lse && timeout 300 "$QEMU_ARM64" -cpu max "$T/thr_lse" > "$T/thr_lse.txt" 2>&1
  [ "$(tr '\n' ' ' < "$T/thr_lse.txt")" = "fetch_add=400000 mutex=400000 " ] && ok "arm64 +lse: 4 Threads x 100000 == 400000" || nok "arm64 +lse: Mehrthreadprobe" "$(cat "$T/thr_lse.txt")"
fi

echo "=== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
