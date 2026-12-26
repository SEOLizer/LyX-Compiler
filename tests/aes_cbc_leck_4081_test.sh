#!/usr/bin/env bash
# tests/aes_cbc_leck_4081_test.sh -- #4081: AES-CBC (128/192/256, beide Richtungen) und die
# Schluesselexpansion geben ihre Arbeitspuffer frei. Gemessen: Spitzenspeicher nach 120000
# Aufrufen (vorher rund 63 MB, jetzt rund 8 MB).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/a.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.crypto.aes;
fn main(): int64 {
  var k: int64 := alloc(32); var iv: int64 := alloc(16); var p: int64 := alloc(48); var c: int64 := alloc(64); var d: int64 := alloc(64);
  var i: int64 := 0;
  while (i < 20000) {
    var n: int64 := AES128CBCEncrypt(k as pchar, iv as pchar, p as pchar, 40, c as pchar);
    AES128CBCDecrypt(k as pchar, iv as pchar, c as pchar, n, d as pchar);
    n := AES256CBCEncrypt(k as pchar, iv as pchar, p as pchar, 40, c as pchar);
    AES256CBCDecrypt(k as pchar, iv as pchar, c as pchar, n, d as pchar);
    n := AES192CBCEncrypt(k as pchar, iv as pchar, p as pchar, 40, c as pchar);
    AES192CBCDecrypt(k as pchar, iv as pchar, c as pchar, n, d as pchar);
    i := i + 1;
  }
  // Rueckweg je Groesse und die falsche Fuellung (auch sie gibt frei).
  poke8(p, 90);
  var n1: int64 := AES128CBCEncrypt(k as pchar, iv as pchar, p as pchar, 40, c as pchar);
  PrintInt(AES128CBCDecrypt(k as pchar, iv as pchar, c as pchar, n1, d as pchar)); PrintLn("");
  PrintInt(peek8(d)); PrintLn("");
  i := 0;
  var f: int64 := 0;
  while (i < 20000) {
    poke8(c + 47, peek8(c + 47) ^ 1);
    if (AES256CBCDecrypt(k as pchar, iv as pchar, c as pchar, 48, d as pchar) < 0) { f := f + 1; }
    i := i + 1;
  }
  PrintInt(f > 10000); PrintLn("");
  return 0;
}
EOF
"$LYXC" "$TMP/a.lyx" --std-path="$ROOT" -o "$TMP/a" >"$TMP/c.log" 2>&1 || { echo "FAIL uebersetzt nicht"; grep -i error "$TMP/c.log"; exit 1; }
got="$(ulimit -v 4000000; /usr/bin/time -o "$TMP/rss" -f '%M' timeout 300 "$TMP/a")"
kb="$(tail -1 "$TMP/rss")"
want=$'40\n90\n1'
[ "$got" = "$want" ] || { echo "FAIL Werte: '$got' statt '$want'"; exit 1; }
[ "$kb" -lt 25000 ] || { echo "FAIL Spitzenspeicher $kb KB"; exit 1; }
echo "PASS AES-CBC ohne Leck ($kb KB)"
