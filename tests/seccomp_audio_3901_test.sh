#!/usr/bin/env bash
# tests/seccomp_audio_3901_test.sh — #3901: Aufrufe, die die Tonausgabe ueber das
# ALSA-Standardgeraet braucht und die KEINE Capability freigab. Kein Tongeraet
# noetig: gelesen wird der erzeugte Filter bzw. die Wirkung am Aufruf.
# Beide Richtungen: der genannte Name gibt frei, ohne ihn (und mit audio.play,
# #1873) bleibt der Aufruf gesperrt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
BASIS="system.exit, system.memory.heap"

# bau <caps> <rumpf>
bau() {
  printf '@capabilities([%s])\nunit main;\nimport std.io;\nfn main(): int64 {\n%s\n  return 0;\n}\n' "$1" "$2" > "$TMP/p.lyx"
  "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/p.log" 2>&1 || { cat "$TMP/p.log"; echo "FAIL: Uebersetzung [$1]"; exit 1; }
}
le32() { printf '%02x%02x%02x%02x' $(($1 & 255)) $(($1 >> 8 & 255)) $(($1 >> 16 & 255)) $(($1 >> 24 & 255)); }
# Steht "JEQ nr; RET ALLOW" (ohne Argumentpruefung) im Erzeugnis?
frei() { od -An -v -tx1 "$TMP/p" | tr -d ' \n' | grep -c "15000001$(le32 "$1")060000000000ff7f" > /dev/null; }
# nr_test <nr> <name> <caps> <ja|nein>
nr_test() {
  local ist=nein; frei "$1" && ist=ja
  [ "$ist" = "$4" ] && echo "PASS $2 [$3] frei=$ist" || { echo "FAIL $2 [$3] frei=$ist statt $4"; FAIL=1; }
}

SCHED="143:sched_getparam 145:sched_getscheduler 146:sched_get_priority_max 147:sched_get_priority_min"
bau "$BASIS, process.sched" ""
for p in $SCHED; do nr_test "${p%:*}" "${p#*:}" "process.sched" ja; done
# getres[ug]id: Basissatz wie getuid
nr_test 118 getresuid process.sched ja; nr_test 120 getresgid process.sched ja
bau "$BASIS, audio.play, process.signal, process.fork, io.wait" ""
for p in $SCHED; do nr_test "${p%:*}" "${p#*:}" "ohne process.sched" nein; done

# lauf <Name> <caps> <rumpf> <frei|gesperrt>   (SIGSYS = 159)
lauf() {
  bau "$2" "$3"
  ( ulimit -c 0; "$TMP/p" > /dev/null 2>&1 ) 2>/dev/null; local rc=$? ist=frei
  [ "$rc" = 159 ] && ist=gesperrt
  [ "$ist" = "$4" ] && echo "PASS $1: $ist" || { echo "FAIL $1: $ist (rc=$rc) statt $4"; FAIL=1; }
}
TC2='  var t: int64 := alloc(64); var r: int64 := sys_ioctl(0, 2150388778, t);'   # TCGETS2
lauf "TCGETS2 mit system.tty"  "$BASIS, system.tty" "$TC2" frei
lauf "TCGETS2 ohne system.tty" "$BASIS, audio.play" "$TC2" gesperrt
SEAL='  var r: int64 := sys_fcntl(0, 1033, 0);'                                   # F_ADD_SEALS
GSEAL='  var r: int64 := sys_fcntl(0, 1034, 0);'                                  # F_GET_SEALS
lauf "F_ADD_SEALS mit fs.create"  "$BASIS, fs.create" "$SEAL" frei
lauf "F_GET_SEALS mit fs.create"  "$BASIS, fs.create" "$GSEAL" frei
lauf "F_ADD_SEALS ohne fs.create" "$BASIS, fs.read"   "$SEAL" gesperrt

[ "$FAIL" = 0 ] && echo "PASS" || { echo "FAIL"; exit 1; }
