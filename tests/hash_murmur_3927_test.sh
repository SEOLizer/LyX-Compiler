#!/usr/bin/env bash
# tests/hash_murmur_3927_test.sh — #3927: MurmurHash2 und MurmurHash3_x86_32. Sollwerte aus
# der Referenz (aappleby/smhasher); die Reihe fasst Laengen 0..300, 4 Seeds, Bytes >= 128.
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
pub fn main(): int64 {
  if (HashMurmur2(""c, 1234) != 2580988821) { fehler += 1; PrintStr("m2 \n"c); }
  if (HashMurmur3_32(""c, 1234) != 254590987) { fehler += 1; PrintStr("m3 \n"c); }
  if (HashMurmur2("a"c, 1234) != 817334420) { fehler += 1; PrintStr("m2 a\n"c); }
  if (HashMurmur3_32("a"c, 1234) != 1374314456) { fehler += 1; PrintStr("m3 a\n"c); }
  if (HashMurmur2("abcd"c, 1234) != 3384007340) { fehler += 1; PrintStr("m2 abcd\n"c); }
  if (HashMurmur3_32("abcd"c, 1234) != 893017187) { fehler += 1; PrintStr("m3 abcd\n"c); }
  if (HashMurmur2("hello world"c, 1234) != 2962007406) { fehler += 1; PrintStr("m2 hello world\n"c); }
  if (HashMurmur3_32("hello world"c, 1234) != 3073203559) { fehler += 1; PrintStr("m3 hello world\n"c); }
  var buf: int64 := alloc(400);
  var a2: int64 := 0; var a3: int64 := 0; var s: int64 := 0;
  while (s < 4) {
    var seed: int64 := 0;
    if (s == 1) { seed := 1234; }
    if (s == 2) { seed := 0xffffffff; }
    if (s == 3) { seed := 0x9747b28c; }
    var n: int64 := 0;
    while (n <= 300) {
      var i: int64 := 0;
      while (i < n) { poke8(buf + i, (i * 7 + n) % 255 + 1); i += 1; }
      poke8(buf + n, 0);
      var r2: int64 := HashMurmur2(buf as pchar, seed);
      var r3: int64 := HashMurmur3_32(buf as pchar, seed);
      if (r2 < 0 || r2 > 0xffffffff || r3 < 0 || r3 > 0xffffffff) { fehler += 1; }
      a2 := a2 * 31 + r2; a3 := a3 * 31 + r3;
      n += 1;
    }
    s += 1;
  }
  if (a2 != 0 - 1454580899890824706) { fehler += 1; PrintStr("m2 reihe\n"c); }
  if (a3 != 1030985164684399161) { fehler += 1; PrintStr("m3 reihe\n"c); }
  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 60 "$TMP/p")"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "$out" | head -20; echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
