#!/usr/bin/env bash
# tests/zlib_adler_3345_test.sh — ZlibDecompress und ZlibDecompressBounded pruefen
# den Adler-32-Trailer (#3345).
#
# Beide Seiten werden gemessen: der unveraenderte Strom wird ANGENOMMEN (Laenge
# und Inhalt stimmen), der mit veraendertem oder abgeschnittenem Trailer wird
# ABGELEHNT (-1). Die Obergrenze bleibt unterscheidbar: zu kleiner Puffer
# ergibt -2, nicht -1. Die Sollwerte sind von Hand festgelegt.
# Vor dem Fix lieferten die veraenderten Faelle 23 (Erfolg): der Test war rot.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/z.lyx" <<'EOF'
import std.io;
import std.zlib;
// Kopie des Stroms in einen frischen Puffer; Trailer-Byte veraendert oder nicht.
fn kopie(src: int64, n: int64, flip: int64): int64 {
  var d: int64 := alloc(n);
  var i: int64 := 0;
  while (i < n) { poke8(d + i, peek8(src + i)); i += 1; }
  if (flip != 0) { poke8(d + n - 1, peek8(d + n - 1) ^ 1); }
  return d;
}
fn gleich(a: int64, b: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i < n) { if (peek8(a + i) != peek8(b + i)) { return 0; } i += 1; }
  return 1;
}
fn main(): int64 {
  var text: pchar := "hello world hello world";
  var tlen: int64 := 23;
  var cap: int64 := ZlibCompressBound(tlen);
  var comp: int64 := alloc(cap);
  var clen: int64 := ZlibCompressDefault(text, tlen, comp as pchar);
  var out: int64 := alloc(256);
  PrintLn(clen);
  // Unveraendert: angenommen, Laenge 23, Inhalt gleich.
  var n1: int64 := ZlibDecompress(comp as pchar, clen, out as pchar);
  PrintLn(n1);
  PrintLn(gleich(out, text as int64, tlen));
  // Trailer-Byte veraendert: abgelehnt.
  var bad: int64 := kopie(comp, clen, 1);
  PrintLn(ZlibDecompress(bad as pchar, clen, out as pchar));
  // Trailer abgeschnitten (zwei Byte fehlen): abgelehnt.
  PrintLn(ZlibDecompress(comp as pchar, clen - 2, out as pchar));
  // Begrenzt: unveraendert mit Obergrenze 64 angenommen.
  PrintLn(ZlibDecompressBounded(comp as pchar, clen, out as pchar, 64));
  // Begrenzt: veraendert abgelehnt.
  PrintLn(ZlibDecompressBounded(bad as pchar, clen, out as pchar, 64));
  // Begrenzt: Puffer zu klein bleibt -2 (nicht als Stromfehler -1 verwechselt).
  PrintLn(ZlibDecompressBounded(comp as pchar, clen, out as pchar, 10));
  return 0;
}
EOF

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/z.lyx" -o "$TMP/z") >"$TMP/z.log" 2>&1; then
  ulimit -v 4000000
  timeout 20 "$TMP/z" > "$TMP/out" 2>&1
  zeile() { sed -n "$1p" "$TMP/out"; }
  [ "$(zeile 2)" = 23 ] && ok "unveraenderter Strom: ZlibDecompress liefert 23" || no "unveraendert Laenge" "erhalten '$(zeile 2)'"
  [ "$(zeile 3)" = 1 ] && ok "unveraenderter Strom: Inhalt gleich dem Original" || no "unveraendert Inhalt" "erhalten '$(zeile 3)'"
  [ "$(zeile 4)" = -1 ] && ok "veraenderter Adler-32-Trailer: ZlibDecompress lehnt ab (-1)" || no "veraendert abgelehnt" "erhalten '$(zeile 4)'"
  [ "$(zeile 5)" = -1 ] && ok "fehlender Trailer: ZlibDecompress lehnt ab (-1)" || no "fehlender Trailer" "erhalten '$(zeile 5)'"
  [ "$(zeile 6)" = 23 ] && ok "unveraenderter Strom: ZlibDecompressBounded(64) liefert 23" || no "Bounded unveraendert" "erhalten '$(zeile 6)'"
  [ "$(zeile 7)" = -1 ] && ok "veraenderter Trailer: ZlibDecompressBounded lehnt ab (-1)" || no "Bounded veraendert" "erhalten '$(zeile 7)'"
  [ "$(zeile 8)" = -2 ] && ok "zu kleiner Puffer: ZlibDecompressBounded(10) bleibt -2" || no "Bounded Puffer" "erhalten '$(zeile 8)'"
else
  no "Uebersetzung" "$(grep -i error "$TMP/z.log" | head -1)"
fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
