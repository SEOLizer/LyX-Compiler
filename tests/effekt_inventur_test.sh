#!/usr/bin/env bash
# tests/effekt_inventur_test.sh -- #3666: jede Syscall-Stelle eines Probeprogramms
# ist einer Zeile von docs/cdc-effektquellen.md zugeordnet (0 unbestimmt).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
W="$ROOT/tools/effekt_scan.py"; L="$ROOT/docs/cdc-effektquellen.md"
cat > "$TMP/probe.lyx" <<'LYX'
import std.fs;
type K = class { a: int64; };
@capabilities([fs.create, fs.delete, fs.meta, fs.perm, fs.read, fs.write, system.time, network.tcp.connect])
fn main(): int64 {
  var b: int64 := 0;
  var r: int64 := ReadFile("a"c, "b"c, 0) + WriteFile("a"c, "b"c, 0);
  var ok: bool := Rename("a"c, "b"c);
  ok := Symlink("a"c, "b"c);
  b := DirList("."c);
  var t: pchar := TmpFile();
  ok := FileCopy("a"c, "b"c);
  var s: pchar := StrConcat("a"c, "b"c);
  var k: K := new K();
  return sys_getpid() + sys_socket(2, 1, 0);
}
LYX
if LYXC="$LYXC" python3 -I "$W" pruefen "$L" "$TMP/probe.lyx" > "$TMP/o" 2>&1; then
  echo "PASS $(tail -1 "$TMP/o")"; else echo "FAIL Probe: $(cat "$TMP/o")"; FAIL=1; fi
# Gegenprobe: fehlt rename in der Liste, muss genau diese Stelle gemeldet werden.
sed 's/rename (82)/rename/g' "$L" > "$TMP/ohne.md"
if ! LYXC="$LYXC" python3 -I "$W" pruefen "$TMP/ohne.md" "$TMP/probe.lyx" > "$TMP/o" 2>&1 && grep -q 'Nummer 82' "$TMP/o"; then
  echo "PASS Liste ohne rename wird gemeldet"; else echo "FAIL Gegenprobe: $(cat "$TMP/o")"; FAIL=1; fi
exit $FAIL
