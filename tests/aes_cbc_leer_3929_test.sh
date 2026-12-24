#!/usr/bin/env bash
# tests/aes_cbc_leer_3929_test.sh — #3929: CBC lieferte fuer leeren Klartext 0 Byte
# statt eines PKCS#7-Blocks. Werte von OpenSSL (Schluessel 00..1f, IV 00..0f).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.crypto.aes;

fn hex(p: int64): void {
  var d: int64 := "0123456789abcdef"c as int64;
  var i: int64 := 0; var b: int64 := alloc(33);
  while (i < 16) { var v: int64 := peek8(p + i) & 255;
    poke8(b + i * 2, peek8(d + (v >> 4))); poke8(b + i * 2 + 1, peek8(d + (v & 15))); i := i + 1; }
  poke8(b + 32, 0); PrintStr(b as pchar); PrintStr("\n"c);
}
fn zahl(n: int64): void { PrintInt(n); PrintStr("\n"c); }
pub fn main(): int64 {
  var k: int64 := alloc(32); var iv: int64 := alloc(16); var i: int64 := 0;
  while (i < 32) { poke8(k + i, i); i := i + 1; }
  i := 0; while (i < 16) { poke8(iv + i, i); i := i + 1; }
  var p: int64 := alloc(64); var c: int64 := alloc(64); var d: int64 := alloc(64);
  zahl(AES128CBCEncrypt(k as pchar, iv as pchar, p as pchar, 0, c as pchar)); hex(c);
  zahl(AES128CBCDecrypt(k as pchar, iv as pchar, c as pchar, 16, d as pchar));
  zahl(AES192CBCEncrypt(k as pchar, iv as pchar, p as pchar, 0, c as pchar)); hex(c);
  zahl(AES192CBCDecrypt(k as pchar, iv as pchar, c as pchar, 16, d as pchar));
  zahl(AES256CBCEncrypt(k as pchar, iv as pchar, p as pchar, 0, c as pchar)); hex(c);
  zahl(AES256CBCDecrypt(k as pchar, iv as pchar, c as pchar, 16, d as pchar));
  zahl(AES128CBCEncrypt(k as pchar, iv as pchar, p as pchar, -1, c as pchar));
  zahl(AES256CBCEncrypt(k as pchar, iv as pchar, p as pchar, -1, c as pchar));
  zahl(AESEncryptOutputSize(0));
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 30 "$TMP/p")"; rc=$?
soll="$(cat <<'SOLL'
16
07feef74e1d5036e900eee118e949293
0
16
93ae3b7f9fc2e8159d05a6a9f5e24f2d
0
16
e9c3ef8ab23453e6f0749cd636e7a88e
0
0
0
16
SOLL
)"
[ "$rc" = 0 ] && [ "$out" = "$soll" ] || { echo "$out"; echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
