#!/usr/bin/env bash
# #4130: -1 ist ein gueltiger Zeitstempel; QueryFileTimes trennt Status und
# Wert. FileModTime/FileAccessTime behalten ihr Verhalten (-1 bei Fehler).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/z.lyx" <<'LYX'
unit main;
import std.io;
import std.fs;

fn main(): int64 {
  var p: pchar := GetArg(1) as pchar;
  var t: FileTimes := QueryFileTimes(p);
  if (t.ok) { Print("ok "); } else { Print("fehler "); }
  PrintInt(t.mtime); Print(" "); PrintInt(t.atime); Print(" alt ");
  PrintInt(FileModTime(p)); Print(" "); PrintInt(FileAccessTime(p));
  PrintLn("");
  return 0;
}
LYX
( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/z.lyx" -o "$TMP/z" ) > "$TMP/bau.log" 2>&1 \
  || { echo "FAIL Uebersetzung"; tail -20 "$TMP/bau.log"; exit 1; }

FEHL=0
pruefe() { # name pfad erwartet
  local ist; ist="$(ulimit -v 4000000; timeout 30 "$TMP/z" "$2")"
  if [ "$ist" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: erwartet '$3', ist '$ist'"; FEHL=1; fi
}
# mtime atime -- getrennt gesetzt, damit vertauschte Felder auffallen
for paar in "-1 -1" "0 -2" "-2 0" "-1 1000" "1000 -1"; do
  set -- $paar
  f="$TMP/f_${1}_${2}"; : > "$f"
  touch -m -d "@$1" "$f"; touch -a -d "@$2" "$f"
  if [ "$(stat -c '%Y %X' "$f")" != "$1 $2" ]; then echo "SKIP Dateisystem haelt @$1/@$2 nicht"; continue; fi
  pruefe "mtime=$1 atime=$2" "$f" "ok $1 $2 alt $1 $2"
done
pruefe "fehlender Pfad" "$TMP/gibtsnicht" "fehler 0 0 alt -1 -1"
exit $FEHL
