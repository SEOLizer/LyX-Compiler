#!/usr/bin/env bash
# tests/hash_blake3_3903_test.sh — #3903: BLAKE3 ueber alle Bloecke und Chunks, offizielle
# Testvektoren (BLAKE3-team/BLAKE3 test_vectors.json, erste 32 bzw. 8 Byte).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.string;
import std.hash;

var fehler: int64 := 0;
fn gleich(a: pchar, b: pchar): bool {
  if (StrLen(a) != StrLen(b)) { return false; }
  var i: int64 := 0;
  while (i < StrLen(a)) { if (StrCharAt(a, i) != StrCharAt(b, i)) { return false; } i += 1; }
  return true;
}
fn hex(p: int64): pchar {
  var d: int64 := "0123456789abcdef"c as int64;
  var o: int64 := alloc(65); var i: int64 := 0;
  while (i < 8) { var v: int64 := (p >> (56 - i * 8)) & 255;
    poke8(o + i * 2, peek8(d + (v >> 4))); poke8(o + i * 2 + 1, peek8(d + (v & 15))); i += 1; }
  poke8(o + 16, 0); return o as pchar;
}
var puf: int64 := 0;
// Offizielle Eingabe: i % 251. HashBLAKE3Bytes = erste 8 Byte.
fn v(n: int64, soll: pchar) {
  var kurz: pchar := alloc(17) as pchar; var i: int64 := 0;
  while (i < 16) { StrSetChar(kurz, i, StrCharAt(soll, i)); i += 1; }
  StrSetChar(kurz, 16, 0);
  if (!gleich(hex(HashBLAKE3Bytes(puf as pchar, n)), kurz)) { fehler += 1; PrintStr("bytes "c); PrintInt(n); PrintStr("\n"c); }
}
// Volle 32 Byte ueber die Zeichenketten-Fassung (NUL-frei), dazu HashBLAKE3.
fn h(s: pchar, soll: pchar) {
  if (!gleich(HashBLAKE3Hex(s), soll)) { fehler += 1; PrintStr("hex "c); PrintStr(soll); PrintStr(" -> "c); PrintStr(HashBLAKE3Hex(s)); PrintStr("\n"c); }
  if (HashBLAKE3(s) != HashBLAKE3Bytes(s, StrLen(s))) { fehler += 1; PrintStr("int64\n"c); }
}
fn rein(n: int64, c: int64, letzt: int64): pchar {
  var s: int64 := alloc(n + 1); var i: int64 := 0;
  while (i < n) { var x: int64 := 65; if (i >= 64) { x := c; } poke8(s + i, x); i += 1; }
  if (letzt != 0) { poke8(s + 64, letzt); }
  poke8(s + n, 0); return s as pchar;
}
pub fn main(): int64 {
  puf := alloc(102400); var i: int64 := 0;
  while (i < 102400) { poke8(puf + i, i % 251); i += 1; }
  v(0, "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"c);
  v(1, "2d3adedff11b61f14c886e35afa036736dcd87a74d27b5c1510225d0f592e213"c);
  v(2, "7b7015bb92cf0b318037702a6cdd81dee41224f734684c2c122cd6359cb1ee63"c);
  v(3, "e1be4d7a8ab5560aa4199eea339849ba8e293d55ca0a81006726d184519e647f"c);
  v(4, "f30f5ab28fe047904037f77b6da4fea1e27241c5d132638d8bedce9d40494f32"c);
  v(5, "b40b44dfd97e7a84a996a91af8b85188c66c126940ba7aad2e7ae6b385402aa2"c);
  v(6, "06c4e8ffb6872fad96f9aaca5eee1553eb62aed0ad7198cef42e87f6a616c844"c);
  v(7, "3f8770f387faad08faa9d8414e9f449ac68e6ff0417f673f602a646a891419fe"c);
  v(8, "2351207d04fc16ade43ccab08600939c7c1fa70a5c0aaca76063d04c3228eaeb"c);
  v(63, "e9bc37a594daad83be9470df7f7b3798297c3d834ce80ba85d6e207627b7db7b"c);
  v(64, "4eed7141ea4a5cd4b788606bd23f46e212af9cacebacdc7d1f4c6dc7f2511b98"c);
  v(65, "de1e5fa0be70df6d2be8fffd0e99ceaa8eb6e8c93a63f2d8d1c30ecb6b263dee"c);
  v(127, "d81293fda863f008c09e92fc382a81f5a0b4a1251cba1634016a0f86a6bd640d"c);
  v(128, "f17e570564b26578c33bb7f44643f539624b05df1a76c81f30acd548c44b45ef"c);
  v(129, "683aaae9f3c5ba37eaaf072aed0f9e30bac0865137bae68b1fde4ca2aebdcb12"c);
  v(1023, "10108970eeda3eb932baac1428c7a2163b0e924c9a9e25b35bba72b28f70bd11"c);
  v(1024, "42214739f095a406f3fc83deb889744ac00df831c10daa55189b5d121c855af7"c);
  v(1025, "d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444"c);
  v(2048, "e776b6028c7cd22a4d0ba182a8bf62205d2ef576467e838ed6f2529b85fba24a"c);
  v(2049, "5f4d72f40d7a5f82b15ca2b2e44b1de3c2ef86c426c95c1af0b6879522563030"c);
  v(3072, "b98cb0ff3623be03326b373de6b9095218513e64f1ee2edd2525c7ad1e5cffd2"c);
  v(3073, "7124b49501012f81cc7f11ca069ec9226cecb8a2c850cfe644e327d22d3e1cd3"c);
  v(4096, "015094013f57a5277b59d8475c0501042c0b642e531b0a1c8f58d2163229e969"c);
  v(4097, "9b4052b38f1c5fc8b1f9ff7ac7b27cd242487b3d890d15c96a1c25b8aa0fb995"c);
  v(5120, "9cadc15fed8b5d854562b26a9536d9707cadeda9b143978f319ab34230535833"c);
  v(5121, "628bd2cb2004694adaab7bbd778a25df25c47b9d4155a55f8fbd79f2fe154cff"c);
  v(6144, "3e2e5b74e048f3add6d21faab3f83aa44d3b2278afb83b80b3c35164ebeca205"c);
  v(6145, "f1323a8631446cc50536a9f705ee5cb619424d46887f3c376c695b70e0f0507f"c);
  v(7168, "61da957ec2499a95d6b8023e2b0e604ec7f6b50e80a9678b89d2628e99ada77a"c);
  v(7169, "a003fc7a51754a9b3c7fae0367ab3d782dccf28855a03d435f8cfe74605e7817"c);
  v(8192, "aae792484c8efe4f19e2ca7d371d8c467ffb10748d8a5a1ae579948f718a2a63"c);
  v(8193, "bab6c09cb8ce8cf459261398d2e7aef35700bf488116ceb94a36d0f5f1b7bc3b"c);
  v(16384, "f875d6646de28985646f34ee13be9a576fd515f76b5b0a26bb324735041ddde4"c);
  v(31744, "62b6960e1a44bcc1eb1a611a8d6235b6b4b78f32e7abc4fb4c6cdcce94895c47"c);
  v(102400, "bc3e3d41a1146b069abffad3c0d44860cf664390afce4d9661f7902e7943e085"c);
  h("abc"c, "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"c);
  h("abcde"c, "0648c03b5ad9bb6ddf8306eef6a33ebae8f89cb4741150c1ae9cd662fdcc1ee2"c);
  h(rein(65, 120, 120), "40ef76ba21b344f4562c87e7099b447c1277f9c6ea1cd20b47c943404c3c2225"c);
  h(rein(65, 121, 121), "4aeb49a338614b2d1ee05261c3087330617bd62c1b98da2eeb4df2cc6a8eb507"c);
  h(rein(200, 66, 0), "1f76aa4994d9e3f5721fd66eee606d5c71d285d13256aa3adc5938fd99f22115"c);
  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 60 "$TMP/p")"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "$out" | head -20; echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
