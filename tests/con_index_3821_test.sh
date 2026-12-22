#!/usr/bin/env bash
# tests/con_index_3821_test.sh -- #3821: Index auf ein Konstantenfeld in einem
# Konstantenausdruck. Vorher: `con B := A[1]` war still 0,
# `var buf: int64[A[1]]` (Modulebene) brach im Codegen ab, und ein con-Feld mit
# anderem Elementtyp als int64 (pchar, f64, ...) war nicht indizierbar.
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
# Elementtypen ausser int64: das Feld gab es nicht, der Zugriff endete im Codegen
# mit "Indexzugriff auf einen Ausdruck ohne Elementtyp" (der eigentliche Repro).
cat > "$TMP/t.lyx" <<'LYX'
con NAMEN: [3]pchar := ["a"c, "bb"c, "ccc"c];
con W: [3]f64 := [1.5, 2.5, 3.5];
con B: [3]bool := [true, false, true];
con U: [3]uint8 := [200, 2, 3];
con I: [3]int32 := [0 - 5, 2, 3];
fn main(): int64 {
  var i: int64 := 1; var j: int64 := 2;
  PrintStr(NAMEN[i]); PrintStr(" "c); PrintStr(NAMEN[j]); PrintStr(" "c);
  PrintFloat(W[j]); PrintStr(" "c);
  if B[i] { PrintInt(1); } else { PrintInt(0); }
  PrintStr(" "c); PrintInt(U[0]); PrintStr(" "c); PrintInt(I[0]);
  return 0;
}
LYX
"$LYXC" "$TMP/t.lyx" -o "$TMP/t" >/dev/null 2>"$TMP/t.err" || { echo "FAIL Elementtypen: $(grep -m1 -i error "$TMP/t.err")"; FAIL=1; }
got="$("$TMP/t" 2>&1)"
if [ "$got" = "bb ccc 3.500000 0 200 -5" ]; then echo "PASS Elementtypen pchar/f64/bool/uint8/int32"; else echo "FAIL Elementtypen: '$got'"; FAIL=1; fi
printf 'con T: [2]pchar := ["a"c, "b"c];\nfn main(): int64 { T[0] := "x"c; return 0; }\n' > "$TMP/w.lyx"
"$LYXC" "$TMP/w.lyx" -o "$TMP/w" >/dev/null 2>&1; rc=$?
if [ $rc -ne 0 ]; then echo "PASS Schreiben auf con-Feld bleibt abgewiesen"; else echo "FAIL Schreiben auf con-Feld angenommen"; FAIL=1; fi
exit $FAIL
