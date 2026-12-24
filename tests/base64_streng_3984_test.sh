#!/usr/bin/env bash
# tests/base64_streng_3984_test.sh — #3984: DecodeUrlSafe verlor den Restblock
# ungepaddeter Eingaben, Decode nahm ungueltiges Base64 an.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.base64;

var fehler: int64 := 0;
fn D(s: pchar) { var d: int64 := alloc(100); if (Decode(s, d as pchar, 100) != BASE64_INVALID) { fehler += 1; PrintStr("angenommen: "c); PrintStr(s); PrintStr("\n"c); } }
fn U(s: pchar) { var d: int64 := alloc(100); if (DecodeUrlSafe(s, d as pchar, 100) != BASE64_INVALID) { fehler += 1; PrintStr("url angenommen: "c); PrintStr(s); PrintStr("\n"c); } }
fn rund(n: int64, url: bool) {
  var q: int64 := alloc(256); var e: int64 := alloc(256); var d: int64 := alloc(256);
  var i: int64 := 0;
  while (i < n) { poke8(q + i, 33 + (i * 7 + n) % 200); i += 1; }
  poke8(q + n, 0);
  var m: int64 := 0;
  if (url) { EncodeUrlSafe(q as pchar, e as pchar); m := DecodeUrlSafe(e as pchar, d as pchar, DecodedLen(EncodedLen(n)) + 1); }
  else { Encode(q as pchar, e as pchar); m := Decode(e as pchar, d as pchar, n + 1); }
  if (m != n) { fehler += 1; PrintStr("laenge "c); PrintInt(n); PrintStr("\n"c); return; }
  i := 0;
  while (i < n) { if (peek8(d + i) != peek8(q + i)) { fehler += 1; PrintStr("wert "c); PrintInt(n); PrintStr("\n"c); return; } i += 1; }
  if (n > 0) {
    if (url) { m := DecodeUrlSafe(e as pchar, d as pchar, n - 1); } else { m := Decode(e as pchar, d as pchar, n - 1); }
    if (m != BASE64_OVERFLOW) { fehler += 1; PrintStr("overflow "c); PrintInt(n); PrintStr("\n"c); }
  }
}
pub fn main(): int64 {
  D("Zg"c);
  D("Zm9"c);
  D("Zm9vY"c);
  D("Z==="c);
  D("AB=C"c);
  D("A=AA"c);
  D("Zg==Zm9v"c);
  D("Zm9v====junk"c);
  D("Zm9v!"c);
  D("Zm9v\n"c);
  D("="c);
  D("=="c);
  D("===="c);
  D("Zm9v="c);
  U("Q"c);
  U("QUFBQ"c);
  U("QQ="c);
  U("QU=B"c);
  U("QQ+/"c);
  U("QQ==QQ=="c);
  var n: int64 := 0;
  while (n <= 100) { rund(n, false); rund(n, true); n += 1; }
  var d: int64 := alloc(16);
  if (DecodeUrlSafe("QQ=="c, d as pchar, 16) != 1) { fehler += 1; }
  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 30 "$TMP/p")"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "$out" | head -20; echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
