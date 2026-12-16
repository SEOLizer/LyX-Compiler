#!/usr/bin/env bash
# tests/fem_eigen_leak_test.sh — #3306: FemEigenGeneral gibt auf dem Abbruch bei singulaerer
# Masse (LinInverse scheitert) die Hilfspuffer nicht frei. Vorher 24 MB Spitzenspeicher bei
# 200000 Aufrufen, nachher unter 10 MB. Gemessen wird der RSS des Programmlaufs von aussen.
# Gegenprobe: mit regulaerer Masse liefert der Aufruf eine Eigenwertanzahl >= 0.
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

# Singulaere Masse: tM ohne Eintraege
cat > "$TMP/leck.lyx" <<'EOF2'
unit main;
import std.fem.solve;
import std.fem.assemble;
import std.alloc;
fn main(): int64 {
  var tK: int64 := FemTripletsNew(4);
  FemTripletsAdd(tK, 0, 0, 1.0);
  FemTripletsAdd(tK, 1, 1, 1.0);
  var tM: int64 := FemTripletsNew(4);
  var fixed: int64 := alloc(2 * 8);
  poke64(fixed, 0); poke64(fixed + 8, 0);
  var lam: int64 := alloc(8);
  var vec: int64 := alloc(2 * 8);
  var k: int64 := 0;
  var fails: int64 := 0;
  while (k < 200000) {
    if (FemEigenGeneral(tK, tM, 2, fixed, 1, lam, vec) < 0) { fails := fails + 1; }
    k := k + 1;
  }
  PrintLn("fehlschlaege=" + IntToStr(fails));
  return 0;
}
EOF2

# Gegenprobe: regulaere Masse (Einheit), K = diag(1, 2): Eigenwertanzahl >= 0
cat > "$TMP/gegen.lyx" <<'EOF2'
unit main;
import std.fem.solve;
import std.fem.assemble;
import std.alloc;
fn main(): int64 {
  var tK: int64 := FemTripletsNew(4);
  FemTripletsAdd(tK, 0, 0, 1.0);
  FemTripletsAdd(tK, 1, 1, 2.0);
  var tM: int64 := FemTripletsNew(4);
  FemTripletsAdd(tM, 0, 0, 1.0);
  FemTripletsAdd(tM, 1, 1, 1.0);
  var fixed: int64 := alloc(2 * 8);
  poke64(fixed, 0); poke64(fixed + 8, 0);
  var lam: int64 := alloc(8);
  var vec: int64 := alloc(2 * 8);
  var r: int64 := FemEigenGeneral(tK, tM, 2, fixed, 1, lam, vec);
  PrintLn("anzahl=" + IntToStr(r));
  return 0;
}
EOF2

if ! "$LYXC" --std-path="$ROOT" "$TMP/leck.lyx" -o "$TMP/leck" >"$TMP/leck.clog" 2>&1; then
  nok "leck.lyx uebersetzt nicht"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
if ! "$LYXC" --std-path="$ROOT" "$TMP/gegen.lyx" -o "$TMP/gegen" >"$TMP/gegen.clog" 2>&1; then
  nok "gegen.lyx uebersetzt nicht"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi

out=$("$TIMEBIN" -f 'RSS_KB=%M' "$TMP/leck" 2>"$TMP/leck.time"); rc=$?
rss=$(sed -n 's/.*RSS_KB=\([0-9]*\).*/\1/p' "$TMP/leck.time" | tail -1)
if [ "$rc" -eq 0 ] && [ "$out" = "fehlschlaege=200000" ] && [ -n "$rss" ] && [ "$rss" -lt 10000 ]; then
  ok "FemEigenGeneral singulaer: Spitzenspeicher ${rss} KB bei 200000 Aufrufen (Grenze 10000)"
else
  nok "FemEigenGeneral singulaer: rc=$rc out='$out' RSS=${rss:-?} KB (Grenze 10000)"
fi

out=$("$TIMEBIN" -f 'RSS_KB=%M' "$TMP/gegen" 2>"$TMP/gegen.time"); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "anzahl=1" ]; then
  ok "FemEigenGeneral regulaer-Gegenprobe: Anzahl 1 (kleinster Eigenwert)"
else
  nok "FemEigenGeneral regulaer-Gegenprobe: rc=$rc out='$out'"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
