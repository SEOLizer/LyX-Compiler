#!/usr/bin/env bash
# tests/con_index_3821_test.sh -- #3821: Index auf ein Konstantenfeld in einem
# Konstantenausdruck. Vorher: `con B := A[1]` war still 0, und
# `var buf: int64[A[1]]` (Modulebene) brach im Codegen ab.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/a.lyx" <<'LYX'
con A: int64[3] := [10, 20, 30];
con N: int64 := 4;
con B: int64 := A[1];
con C: int64 := A[N - 2] + A[0];
var buf: int64[A[1]];
var buf2: int64[N * 2];
fn main(): int64 {
  buf[19] := 7; buf2[7] := 9;
  PrintInt(B); PrintStr(" "c); PrintInt(C); PrintStr(" "c);
  PrintInt(buf[19]); PrintStr(" "c); PrintInt(buf2[7]); PrintStr(" "c); PrintInt(A[2]);
  return 0;
}
LYX
"$LYXC" "$TMP/a.lyx" -o "$TMP/a" >/dev/null 2>&1 || { echo "FAIL a: uebersetzt nicht"; FAIL=1; }
got="$("$TMP/a" 2>&1)"
if [ "$got" = "20 40 7 9 30" ]; then echo "PASS Werte"; else echo "FAIL Werte: '$got' (erwartet '20 40 7 9 30')"; FAIL=1; fi
# Gegenprobe: Index ausserhalb ist ein Uebersetzungsfehler, kein stilles 0.
cat > "$TMP/b.lyx" <<'LYX'
con A: int64[3] := [10, 20, 30];
con B: int64 := A[5];
fn main(): int64 { PrintInt(B); return 0; }
LYX
"$LYXC" "$TMP/b.lyx" -o "$TMP/b" >/dev/null 2>"$TMP/b.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "ausserhalb" "$TMP/b.err"; then echo "PASS Index ausserhalb gemeldet"; else echo "FAIL Index ausserhalb: rc=$rc"; FAIL=1; fi
exit $FAIL
