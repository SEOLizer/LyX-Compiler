#!/usr/bin/env bash
# tests/cdc_extern_grant_test.sh -- grant/restrict an `extern fn`: Parser wie
# ebnf.md ExternFnDecl ("[" Liste "]" oder Pfad, grant vor restrict, je einmal).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { printf '@cap(system.ffi) extern fn f(): int64 link "libc.so.6" %s;\nfn main(): int64 { return 0; }\n' "$1" > "$TMP/p.lyx"
  (cd "$TMP" && timeout 60 "$LYXC" p.lyx --std-path="$ROOT" -o p > o.txt 2>&1); }
for k in 'grant system.time' 'grant [fs.read, system.time]' 'restrict fs.read' 'grant [fs.read] restrict [fs.read]'; do
  if bau "$k" && grep -q 'wirkt nicht' "$TMP/o.txt"; then ok "gut: $k"; else nok "gut: $k: $(head -3 "$TMP/o.txt")"; fi
done
for k in 'grant fs.read, system.time' 'restrict [fs.read] grant [fs.read]' 'grant [fs.read] grant [fs.read]' 'grant [fs.read fs.write]' 'grant [1 + 2]'; do
  if bau "$k"; then nok "schlecht: $k uebersetzt"; else ok "schlecht: $k"; fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
