#!/usr/bin/env bash
# tests/pde_leak_test.sh — #3306: PdePoisson2D gibt auf den Fehlerpfaden (Vertraeglichkeit
# verletzt, Dirichlet fehlt; Assemblierung scheitert) den Grid-Kopf, b, x und die Matrix
# nicht frei. Vorher 738 MB Spitzenspeicher bei 200000 Fehlaufrufen, nachher unter 1 MB.
#
# Gemessen wird der Spitzenspeicher (RSS) des Programmlaufs von aussen, nicht das
# Ergebnis: ein Leck zeigt sich nur im Speicher. Gegenprobe: derselbe Aufruf mit
# Dirichlet-Rand muss weiter gelingen (die Freigabe darf die Loesung nicht stoeren).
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

# Fehlerpfad: Neumann-Rand mit Last, keine Dirichlet-Knoten -> Vertraeglichkeit verletzt
cat > "$TMP/leck.lyx" <<'EOF'
unit main;
import std.pde;
import std.alloc;
fn main(): int64 {
  var nn: int64 := 8;
  var h: f64 := 1.0 / 8.0;
  var f: int64 := alloc(nn * nn * 8);
  var uo: int64 := alloc(nn * nn * 8);
  var i: int64 := 0;
  while (i < nn * nn) { pokef64(f + i * 8, 1.0); i := i + 1; }
  var bc: int64 := PdeBcNew();
  PdeBcSet(bc, 0, 2, 1.0); PdeBcSet(bc, 1, 2, 1.0); PdeBcSet(bc, 2, 2, 1.0); PdeBcSet(bc, 3, 2, 1.0);
  var k: int64 := 0;
  var okc: int64 := 0;
  while (k < 200000) {
    if (PdePoisson2D(f, nn, nn, h, h, bc, uo)) { okc := okc + 1; }
    k := k + 1;
  }
  PrintLn("erfolgreich=" + IntToStr(okc));
  return 0;
}
EOF

# Gegenprobe: Dirichlet-Rand, Loesung gelingt; 2000 Aufrufe genuegen fuer die Aussage
cat > "$TMP/gegen.lyx" <<'EOF'
unit main;
import std.pde;
import std.alloc;
fn main(): int64 {
  var nn: int64 := 8;
  var h: f64 := 1.0 / 8.0;
  var f: int64 := alloc(nn * nn * 8);
  var uo: int64 := alloc(nn * nn * 8);
  var i: int64 := 0;
  while (i < nn * nn) { pokef64(f + i * 8, 1.0); i := i + 1; }
  var bc: int64 := PdeBcNew();
  PdeBcSet(bc, 0, 1, 0.0); PdeBcSet(bc, 1, 1, 0.0); PdeBcSet(bc, 2, 1, 0.0); PdeBcSet(bc, 3, 1, 0.0);
  var k: int64 := 0;
  var okc: int64 := 0;
  while (k < 2000) {
    if (PdePoisson2D(f, nn, nn, h, h, bc, uo)) { okc := okc + 1; }
    k := k + 1;
  }
  PrintLn("erfolgreich=" + IntToStr(okc));
  return 0;
}
EOF

# Uebersetzen (Ressourcengrenze ueber lyxc_guard), dann messen
if ! "$LYXC" --std-path="$ROOT" "$TMP/leck.lyx" -o "$TMP/leck" >"$TMP/leck.clog" 2>&1; then
  nok "leck.lyx uebersetzt nicht"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi
if ! "$LYXC" --std-path="$ROOT" "$TMP/gegen.lyx" -o "$TMP/gegen" >"$TMP/gegen.clog" 2>&1; then
  nok "gegen.lyx uebersetzt nicht"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi

out=$("$TIMEBIN" -f 'RSS_KB=%M' "$TMP/leck" 2>"$TMP/leck.time"); rc=$?
rss=$(sed -n 's/.*RSS_KB=\([0-9]*\).*/\1/p' "$TMP/leck.time" | tail -1)
if [ "$rc" -eq 0 ] && [ "$out" = "erfolgreich=0" ] && [ -n "$rss" ] && [ "$rss" -lt 10000 ]; then
  ok "Fehlerpfad PdePoisson2D: Spitzenspeicher ${rss} KB bei 200000 Aufrufen (Grenze 10000)"
else
  nok "Fehlerpfad PdePoisson2D: rc=$rc out='$out' RSS=${rss:-?} KB (Grenze 10000)"
fi

out=$("$TIMEBIN" -f 'RSS_KB=%M' "$TMP/gegen" 2>"$TMP/gegen.time"); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "erfolgreich=2000" ]; then
  ok "Dirichlet-Gegenprobe: alle 2000 Aufrufe gelingen"
else
  nok "Dirichlet-Gegenprobe: rc=$rc out='$out'"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
