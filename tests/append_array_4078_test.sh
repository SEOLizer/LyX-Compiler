#!/usr/bin/env bash
# tests/append_array_4078_test.sh -- #4078: push/append mit einem Array derselben Elementart wird
# abgewiesen (vorher: Zeiger als ein Element). Die andere Seite: gueltige Formen liefern Werte.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
quelle() {
  printf 'import src.std.io;\nfn mk(): int64[] { var r: int64[] := [1]; return r; }\nfn main(): int64 { %s return 0; }\n' "$1" > "$TMP/p.lyx"
  rm -f "$TMP/p.bin"
  "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p.bin" >"$TMP/c.log" 2>&1
}
nein() {
  if quelle "$1"; then echo "FAIL angenommen: $1"; FAIL=1
  elif grep -q '#4078' "$TMP/c.log"; then echo "PASS abgewiesen: $1"
  else echo "FAIL andere Meldung: $1"; FAIL=1; fi
}
AB='var a: int64[]; var b: int64[] := [1];'
for r in 'append(a,b);' 'push(a,b);' 'a.append(b);' 'a.push(b);' 'append(a,[5,6]);' 'append(a,mk());'; do nein "$AB $r"; done
nein 'var a: pchar[]; var b: pchar[] := ["x"]; append(a,b);'
nein 'var a: int64[][]; var b: int64[][]; append(a,b);'
nein 'var a: array := []; var b: array := []; append(a,b);'
nein 'var a: array := []; var b: int64[] := [1]; a.push(b);'
nein 'var a: int64[]; var b: array := []; append(a,b);'
nein 'var a: array := []; append(a,[1]);'
nein 'var g: int64[][]; var x: int64[] := [1]; append(g,x); append(g[0],x);'
if quelle 'var a: int64[][]; var b: int64[] := [3]; append(a,b); append(a,[4,5]); a.push(mk()); var c: int64[]; append(c,b[0]); c.push(b.pop()); PrintLn(len(a)); PrintLn(a[1][1]); PrintLn(len(c));' \
   && [ "$("$TMP/p.bin")" = $'3\n5\n2' ]; then echo "PASS gueltige Formen"; else echo "FAIL gueltige Formen"; FAIL=1; fi
exit $FAIL
