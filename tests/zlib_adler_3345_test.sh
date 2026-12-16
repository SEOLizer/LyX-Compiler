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

# --- Gegenprobe mit echten Stroemen aus python3 zlib (nicht aus dem Lauf) -----
# C6: zlib.compress(bytes(range(256))*64, 6) = 16384 Byte; C0: zlib.compress(
# bytes(range(256))*2, 0) = Stored-Block, 512 Byte. Der Inhalt ist i mod 256.
C6="789cedcfd7221000000550421949646666afec2d234966f62ad9ab8c104ac84ca58c5014b2a56113297b36cca651b26535ec15bfd1c33d7f700808f7101193ecdd474a464eb19ff200d5416a9a43b474f40c8c4c87995958d9d8398e707271f3f0f2f10b080a091f15111513979094929691959357503ca6a4aca27a5ced84fa498d539a5ada3aba7aa7f50d0c8d8c4d4ccdcc2d2ccf9cb53a676d636b67efe0e8e4ece27afe829bbb87e7452f6f9f4bbe7efe97af045c0d0c0abe16121a161e11793deac6cd5bd1b7efc4c4c6c5df4d484cba773f39e5c1c3d4b4f447199959d939b979f98f0b9e3c7df6bcb0a8b8a4b4acbca2f24555f5cb9a57af6bebea1b1a9b9a5b5adbda3bdebc7df7beb3abbba7b7efc3c74f9fbf7ced1f181cfaf67df8c7c8e8d8f8c4e4d4f4cf99d9b9f9855fbffffc5d5c5a5e595d5bdfd8dcdafeb743803ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffeffc17f17586ae1d2"
C0="7801010002fffd000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeffe36cff01"
cat > "$TMP/real.lyx" <<'EOF2'
import std.io;
import std.zlib;
fn hexn(c: int64): int64 {
  if (c >= 48 && c <= 57) { return c - 48; }
  return c - 87;
}
// Hex-Text -> Bytepuffer; Rueckgabe Laenge.
fn unhex(h: pchar, hl: int64, out: int64): int64 {
  var i: int64 := 0;
  while (i < hl) {
    poke8(out + i / 2, hexn(StrCharAt(h, i)) * 16 + hexn(StrCharAt(h, i + 1)));
    i += 2;
  }
  return hl / 2;
}
// Geprueft wird der Inhalt: Byte i ist i mod 256.
fn passt(out: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i < n) { if (peek8(out + i) != i - (i / 256) * 256) { return 0; } i += 1; }
  return 1;
}
fn main(): int64 {
  var c6: int64 := alloc(512);
  var n6: int64 := unhex("789cedcfd7221000000550421949646666afec2d234966f62ad9ab8c104ac84ca58c5014b2a56113297b36cca651b26535ec15bfd1c33d7f700808f7101193ecdd474a464eb19ff200d5416a9a43b474f40c8c4c87995958d9d8398e707271f3f0f2f10b080a091f15111513979094929691959357503ca6a4aca27a5ced84fa498d539a5ada3aba7aa7f50d0c8d8c4d4ccdcc2d2ccf9cb53a676d636b67efe0e8e4ece27afe829bbb87e7452f6f9f4bbe7efe97af045c0d0c0abe16121a161e11793deac6cd5bd1b7efc4c4c6c5df4d484cba773f39e5c1c3d4b4f447199959d939b979f98f0b9e3c7df6bcb0a8b8a4b4acbca2f24555f5cb9a57af6bebea1b1a9b9a5b5adbda3bdebc7df7beb3abbba7b7efc3c74f9fbf7ced1f181cfaf67df8c7c8e8d8f8c4e4d4f4cf99d9b9f9855fbffffc5d5c5a5e595d5bdfd8dcdafeb743803ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffef8e38f3ffeffc17f17586ae1d2", 816, c6);
  var c0: int64 := alloc(600);
  var n0: int64 := unhex("7801010002fffd000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeffe36cff01", 1046, c0);
  var out: int64 := alloc(20000);
  PrintLn(n6);
  PrintLn(ZlibDecompress(c6 as pchar, n6, out as pchar));
  PrintLn(passt(out, 16384));
  poke8(c6 + n6 - 1, peek8(c6 + n6 - 1) ^ 1);
  PrintLn(ZlibDecompress(c6 as pchar, n6, out as pchar));
  poke8(c6 + n6 - 1, peek8(c6 + n6 - 1) ^ 1);
  poke8(c6 + n6 - 4, peek8(c6 + n6 - 4) ^ 128);
  PrintLn(ZlibDecompress(c6 as pchar, n6, out as pchar));
  poke8(c6 + n6 - 4, peek8(c6 + n6 - 4) ^ 128);
  PrintLn(ZlibDecompress(c0 as pchar, n0, out as pchar));
  PrintLn(passt(out, 512));
  poke8(c0 + n0 - 2, peek8(c0 + n0 - 2) ^ 1);
  PrintLn(ZlibDecompress(c0 as pchar, n0, out as pchar));
  poke8(c0 + n0 - 2, peek8(c0 + n0 - 2) ^ 1);
  PrintLn(ZlibDecompressBounded(c6 as pchar, n6, out as pchar, 16384));
  PrintLn(ZlibDecompressBounded(c6 as pchar, n6, out as pchar, 16383));
  return 0;
}
EOF2

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/real.lyx" -o "$TMP/real") >"$TMP/real.log" 2>&1; then
  ulimit -v 4000000
  timeout 20 "$TMP/real" > "$TMP/realout" 2>&1
  r() { sed -n "$1p" "$TMP/realout"; }
  [ "$(r 1)" = 408 ] && [ "$(r 2)" = 16384 ] && ok "python-Strom Level 6 (408 Byte) entpackt zu 16384 Byte" || no "python Level 6 Laenge" "Zeilen $(r 1)/$(r 2)"
  [ "$(r 3)" = 1 ] && ok "python-Strom Level 6: Inhalt i mod 256" || no "python Level 6 Inhalt" "erhalten '$(r 3)'"
  [ "$(r 4)" = -1 ] && ok "python-Strom Level 6, letztes Trailer-Byte veraendert: -1" || no "python Trailer-Ende" "erhalten '$(r 4)'"
  [ "$(r 5)" = -1 ] && ok "python-Strom Level 6, erstes Trailer-Byte veraendert: -1" || no "python Trailer-Anfang" "erhalten '$(r 5)'"
  [ "$(r 6)" = 512 ] && ok "python-Stored-Strom: 512 Byte entpackt" || no "python Stored Laenge" "erhalten '$(r 6)'"
  [ "$(r 7)" = 1 ] && ok "python-Stored-Strom: Inhalt i mod 256" || no "python Stored Inhalt" "erhalten '$(r 7)'"
  [ "$(r 8)" = -1 ] && ok "python-Stored-Strom, Trailer veraendert: -1" || no "python Stored Trailer" "erhalten '$(r 8)'"
  [ "$(r 9)" = 16384 ] && ok "Bounded(16384) unveraendert: 16384" || no "Bounded 16384" "erhalten '$(r 9)'"
  [ "$(r 10)" = -2 ] && ok "Bounded(16383): -2 (Puffer zu klein, nicht -1)" || no "Bounded 16383" "erhalten '$(r 10)'"
else
  no "real-Uebersetzung" "$(grep -i error "$TMP/real.log" | head -1)"
fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
