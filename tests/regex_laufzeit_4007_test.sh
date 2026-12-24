#!/usr/bin/env bash
# tests/regex_laufzeit_4007_test.sh — #4007: die Suche legt ihre Puffer einmal je
# Aufruf an, nicht je Startposition. 40000 Zeichen ohne Treffer brauchten 906 ms.
# Die Grenze (300 ms fuer zwanzig Suchen) ist weit; vorher waren es Sekunden.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.time;
import std.regex;

fn rss(): int64 {
  var b: int64 := alloc(256);
  var fd: int64 := open("/proc/self/statm"c, 0, 0);
  var n: int64 := read(fd, b as pchar, 255);
  close(fd);
  var i: int64 := 0;
  while (i < n && peek8(b + i) != 32) { i += 1; }
  i += 1;
  var v: int64 := 0;
  while (i < n && peek8(b + i) >= 48 && peek8(b + i) <= 57) { v := v * 10 + peek8(b + i) - 48; i += 1; }
  return v;
}

pub fn main(): int64 {
  var s: int64 := alloc(40001);
  var i: int64 := 0;
  while (i < 40000) { poke8(s + i, 97); i += 1; }
  poke8(s + 40000, 0);
  var pr: pchar := alloc(1000) as pchar;
  var l: int64 := RegexCompile("b"c, pr, 1000);
  var falsch: int64 := 0;
  var t0: int64 := NowMs();
  i := 0;
  while (i < 20) {
    if (RegexSearchCompiled(pr, l, s as pchar) != -1) { falsch += 1; }
    i += 1;
  }
  var ms: int64 := NowMs() - t0;
  // Kein Speicherzuwachs je Aufruf (#3266), auch ueber die Muster-API.
  i := 0;
  while (i < 100) { RegexSearch("(a|b)+c"c, "abababab"c); i += 1; }
  var vor: int64 := rss();
  i := 0;
  while (i < 5000) { RegexSearch("(a|b)+c"c, "abababab"c); i += 1; }
  var zuwachs: int64 := rss() - vor;
  PrintStr("falsch="c); PrintInt(falsch); PrintStr(" ms="c); PrintInt(ms);
  PrintStr(" zuwachs="c); PrintInt(zuwachs); PrintStr("\n"c);
  if (falsch == 0 && ms < 300 && zuwachs <= 64) { PrintStr("OK\n"c); }
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 1000000; timeout 60 "$TMP/p")"; rc=$?
echo "$out"
echo "$out" | grep -qx OK || { echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
