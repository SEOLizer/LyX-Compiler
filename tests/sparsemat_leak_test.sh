#!/usr/bin/env bash
# tests/sparsemat_leak_test.sh — #3306: SpSolveGmres gibt auf dem Nulldiagonale-Abbruch
# (dgv == 0, Breakdown) die acht Arbeitspuffer nicht frei. Vorher 56 MB Spitzenspeicher bei
# 200000 Aufrufen, nachher unter 1 MB.
#
# Gemessen wird der RSS des Programmlaufs von aussen. Gegenprobe: eine regulaere Matrix
# mit gleichem Aufbau loest sich weiter (Ergebnis true, 2000 Aufrufe).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

TIMEBIN="$(command -v /usr/bin/time || true)"
if [ -z "$TIMEBIN" ]; then echo "FAIL /usr/bin/time fehlt — Speicher NICHT gemessen"; exit 1; fi

# Breakdown: A = diag(0, 1), b = (1, 0) -> Spalte 0 der Hessenberg-Matrix ist null
cat > "$TMP/leck.lyx" <<'EOF'
unit main;
import std.sparsemat;
import std.alloc;
fn main(): int64 {
  var dA: int64 := alloc(4 * 8);
  pokef64(dA, 0.0); pokef64(dA + 8, 0.0); pokef64(dA + 16, 0.0); pokef64(dA + 24, 1.0);
  var a: int64 := SpMatNew();
  SpMatFromDense(dA, 2, 2, a);
  var b: int64 := alloc(2 * 8);
  pokef64(b, 1.0); pokef64(b + 8, 0.0);
  var x: int64 := alloc(2 * 8);
  var k: int64 := 0;
  var okc: int64 := 0;
  while (k < 200000) {
    if (SpSolveGmres(a, b, x, 0.0000000001, 10, 2, 0)) { okc := okc + 1; }
    k := k + 1;
  }
  PrintLn("erfolgreich=" + IntToStr(okc));
  return 0;
}
EOF

# Gegenprobe: regulaere Diagonalmatrix diag(2, 1), b = (1, 1) -> Loesung gelingt
cat > "$TMP/gegen.lyx" <<'EOF'
unit main;
import std.sparsemat;
import std.alloc;
fn main(): int64 {
  var dA: int64 := alloc(4 * 8);
  pokef64(dA, 2.0); pokef64(dA + 8, 0.0); pokef64(dA + 16, 0.0); pokef64(dA + 24, 1.0);
  var a: int64 := SpMatNew();
  SpMatFromDense(dA, 2, 2, a);
  var b: int64 := alloc(2 * 8);
  pokef64(b, 1.0); pokef64(b + 8, 1.0);
  var x: int64 := alloc(2 * 8);
  var k: int64 := 0;
  var okc: int64 := 0;
  while (k < 2000) {
    if (SpSolveGmres(a, b, x, 0.0000000001, 10, 2, 0)) { okc := okc + 1; }
    k := k + 1;
  }
  PrintLn("erfolgreich=" + IntToStr(okc));
  return 0;
}
EOF

if ! "$LYXC" --std-path="$ROOT" "$TMP/leck.lyx" -o "$TMP/leck" >"$TMP/leck.clog" 2>&1; then
  nok "leck.lyx uebersetzt nicht"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
if ! "$LYXC" --std-path="$ROOT" "$TMP/gegen.lyx" -o "$TMP/gegen" >"$TMP/gegen.clog" 2>&1; then
  nok "gegen.lyx uebersetzt nicht"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi

out=$("$TIMEBIN" -f 'RSS_KB=%M' "$TMP/leck" 2>"$TMP/leck.time"); rc=$?
rss=$(sed -n 's/.*RSS_KB=\([0-9]*\).*/\1/p' "$TMP/leck.time" | tail -1)
if [ "$rc" -eq 0 ] && [ "$out" = "erfolgreich=0" ] && [ -n "$rss" ] && [ "$rss" -lt 10000 ]; then
  ok "GMRES Breakdown: Spitzenspeicher ${rss} KB bei 200000 Aufrufen (Grenze 10000)"
else
  nok "GMRES Breakdown: rc=$rc out='$out' RSS=${rss:-?} KB (Grenze 10000)"
fi

out=$("$TIMEBIN" -f 'RSS_KB=%M' "$TMP/gegen" 2>"$TMP/gegen.time"); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "erfolgreich=2000" ]; then
  ok "GMRES regulaer-Gegenprobe: alle 2000 Aufrufe gelingen"
else
  nok "GMRES regulaer-Gegenprobe: rc=$rc out='$out'"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
