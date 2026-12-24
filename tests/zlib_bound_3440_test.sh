#!/usr/bin/env bash
# tests/zlib_bound_3440_test.sh — ZlibCompressBound muss den Kompressor fassen (#3440).
#
# Wirkung statt Wert: der Puffer hat genau ZlibCompressBound(n) Bytes, dahinter
# liegen 64 Waechter-Bytes. Schreibt der Kompressor ueber die Schranke, werden
# die Waechter veraendert (Heap-Ueberlauf, rc 139 in PdfAddImage). Eingabe ist
# der Worst Case (Bytes 144..255 = 9 Bit je Literal), dazu Zufall ueber alle
# 256 Werte. Der Strom muss sich danach wieder zum Original entpacken lassen.
# Vor dem Fix war die Schranke n+190 fuer 300000 Byte, der Strom wuchs auf ~1.1 n:
# der Test war rot.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/z.lyx" <<'EOL'
import std.io;
import std.zlib;
fn fuelle(buf: int64, n: int64, lo: int64, span: int64): void {
  var s: int64 := 12345;
  var i: int64 := 0;
  while (i < n) {
    s := (s * 1103515245 + 12345) & 0x7FFFFFFF;
    poke8(buf + i, lo + ((s >> 8) % span));
    i += 1;
  }
}
// Gibt die Zahl der veraenderten Waechter-Bytes zurueck.
fn waechter(buf: int64, n: int64): int64 {
  var bad: int64 := 0;
  var i: int64 := 0;
  while (i < n) { if (peek8(buf + i) != 165) { bad += 1; } i += 1; }
  return bad;
}
fn gleich(a: int64, b: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i < n) { if (peek8(a + i) != peek8(b + i)) { return 0; } i += 1; }
  return 1;
}
fn lauf(lo: int64, span: int64): void {
  var n: int64 := 300000;
  var inp: int64 := alloc(n);
  fuelle(inp, n, lo, span);
  var cap: int64 := ZlibCompressBound(n);
  var comp: int64 := alloc(cap + 64);
  var k: int64 := 0;
  while (k < 64) { poke8(comp + cap + k, 165); k += 1; }
  var clen: int64 := ZlibCompressDefault(inp as pchar, n, comp as pchar);
  PrintLn(waechter(comp + cap, 64));
  PrintLn(clen <= cap);
  var out: int64 := alloc(n + 16);
  var rc: int64 := ZlibDecompress(comp as pchar, clen, out as pchar);
  PrintLn(rc == n && gleich(out, inp, n) == 1);
}
// Nur Literale (paarweise verschiedene Bytes 144..255, n <= 112, keine Treffer). Geprueft wird fuer jedes n: Strom passt,
// Waechter unveraendert, Strom entpackt sich zum Original.
fn genau(n: int64): int64 {
  var inp: int64 := alloc(n);
  var i: int64 := 0;
  while (i < n) { poke8(inp + i, 144 + i); i += 1; }
  var cap: int64 := ZlibCompressBound(n);
  var comp: int64 := alloc(cap + 64);
  var k: int64 := 0;
  while (k < 64) { poke8(comp + cap + k, 165); k += 1; }
  var clen: int64 := ZlibCompressDefault(inp as pchar, n, comp as pchar);
  var fehler: int64 := 0;
  if (clen > cap) { fehler += 1; }
  if (waechter(comp + cap, 64) != 0) { fehler += 1; }
  var out: int64 := alloc(n + 16);
  if (ZlibDecompress(comp as pchar, clen, out as pchar) != n) { fehler += 1; }
  else if (gleich(out, inp, n) != 1) { fehler += 1; }
  // #3995: die Schranke ist exakt fuer Level 0 (stored) bei kurzen Eingaben;
  // Level 6 waehlt inzwischen die kuerzere Blockform und bleibt darunter.
  if (n <= 23 && ZlibCompress(inp as pchar, n, comp as pchar, 0) != cap) { fehler += 1; }
  if (waechter(comp + cap, 64) != 0) { fehler += 1; }
  return fehler;
}
fn main(): int64 {
  lauf(144, 112);   // Worst Case: 9 Bit je Literal
  lauf(0, 256);     // Zufall ueber alle Werte
  var n: int64 := 1;
  var summe: int64 := 0;
  while (n <= 112) { summe += genau(n); n += 1; }
  PrintLn(summe);
  return 0;
}
EOL

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/z.lyx" -o "$TMP/z") >"$TMP/z.log" 2>&1; then
  ulimit -v 4000000
  timeout 60 "$TMP/z" > "$TMP/out" 2>&1
  zeile() { sed -n "$1p" "$TMP/out"; }
  [ "$(zeile 7)" = 0 ] && ok "n = 1..112 (nur Literale): Strom passt, Level 0 bis 23 Byte = ZlibCompressBound, Waechter frei, Rundlauf" || no "Schranke n=1..112" "Fehlerzahl '$(zeile 7)'"
  for base in 1 4; do
    [ "$(zeile $base)" = 0 ] && ok "Lauf $base: Waechter unveraendert (kein Ueberlauf ueber die Schranke)" || no "Lauf $base Ueberlauf" "veraenderte Waechter-Bytes: '$(zeile $base)'"
    [ "$(zeile $((base+1)))" = true ] && ok "Lauf $base: Strom passt in ZlibCompressBound" || no "Lauf $base Schranke" "erhalten '$(zeile $((base+1)))'"
    [ "$(zeile $((base+2)))" = true ] && ok "Lauf $base: Strom entpackt sich zum Original" || no "Lauf $base Rundlauf" "erhalten '$(zeile $((base+2)))'"
  done
else
  no "Uebersetzung" "$(grep -i error "$TMP/z.log" | head -1)"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
