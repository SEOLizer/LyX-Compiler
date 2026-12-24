#!/usr/bin/env bash
# tests/regex_muster_3980_test.sh — #3980: Backtracking in Gruppen, Klassen-Escapes, \\D \\b (?: lazy {n},
# Ersetzen ohne Textverlust. Positionen aus Python re (re.ASCII).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.regex;

var fehler: int64 := 0;
fn melde(was: pchar, pat: pchar, ist: int64, soll: int64) {
  if (ist == soll) { return; }
  fehler += 1;
  PrintStr(was); PrintStr(" "c); PrintStr(pat); PrintStr(": "c); PrintInt(ist); PrintStr(" statt "c); PrintInt(soll); PrintStr("\n"c);
}
fn fuell(n: int64, c: int64): pchar {
  var p: int64 := alloc(n + 1); var i: int64 := 0;
  while (i < n) { poke8(p + i, c); i += 1; }
  poke8(p + n, 0); return p as pchar;
}
// Muster-API und kompilierte API muessen beide die Position liefern, beide mit Ende.
fn s(pat: pchar, txt: pchar, soll: int64, ende: int64) {
  melde("muster"c, pat, RegexSearch(pat, txt), soll);
  if (soll >= 0) { melde("ende"c, pat, RegexCaptureEnd(0), ende); }
  var pr: pchar := alloc(20000) as pchar;
  var n: int64 := RegexCompile(pat, pr, 20000);
  if (n <= 0) { melde("compile"c, pat, n, 1); return; }
  melde("compiled"c, pat, RegexSearchCompiled(pr, n, txt), soll);
  if (soll >= 0) { melde("compiled-ende"c, pat, RegexCaptureEnd(0), ende); }
}
// Nicht unterstuetzte bzw. ungueltige Syntax: sichtbar, nie "kein Treffer".
fn e(pat: pchar) {
  var pr: pchar := alloc(20000) as pchar;
  melde("compile-fehler"c, pat, RegexCompile(pat, pr, 20000), 0);
  melde("muster-fehler"c, pat, RegexSearch(pat, "abc"c), REGEX_ERR_PATTERN);
}
fn r(pat: pchar, txt: pchar, soll: pchar, anzahl: int64) {
  var d: int64 := alloc(400);
  melde("replace-n"c, pat, RegexReplaceInto(d as pchar, pat, txt, "-"c), anzahl);
  var i: int64 := 0;
  while (true) {
    var x: int64 := peek8(d + i); var y: int64 := peek8(soll as int64 + i);
    if (x != y) { fehler += 1; PrintStr("replace "c); PrintStr(pat); PrintStr(" -> "c); PrintStr(d as pchar); PrintStr("\n"c); return; }
    if (x == 0) { return; }
    i += 1;
  }
}
pub fn main(): int64 {
  s("(a*)a"c, "aaa"c, 0, 3);
  s("(a|ab)c"c, "abc"c, 0, 3);
  s("(foo|foobar)x"c, "foobarx"c, 0, 7);
  s("[\\d]"c, "a1"c, 1, 2);
  s("[\\d]"c, "d"c, -1, -1);
  s("[\\D]"c, "1d"c, 1, 2);
  s("[^\\w]"c, "a_!"c, 2, 3);
  s("[\\s\\S]"c, "a"c, 0, 1);
  s("\\D"c, "a"c, 0, 1);
  s("\\S"c, "a"c, 0, 1);
  s("\\W"c, "!"c, 0, 1);
  s("\\b"c, "a b"c, 0, 0);
  s("\\bb"c, "ab b"c, 3, 4);
  s("\\Bb"c, "b ab"c, 3, 4);
  s("(ab){2}"c, "abab"c, 0, 4);
  s("a+?"c, "aaa"c, 0, 1);
  s("a*?b"c, "aab"c, 0, 3);
  s("(?:ab)"c, "ab"c, 0, 2);
  s("a{,3}"c, "aa"c, 0, 2);
  s("a{2,}"c, "xaaaa"c, 1, 5);
  s("a{1,3}?"c, "aaa"c, 0, 1);
  s("(a){0}b"c, "b"c, 0, 1);
  s("a{x"c, "a{x"c, 0, 3);
  s("^a|b"c, "xb"c, 1, 2);
  s("^(a)*$"c, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"c, 0, 200);
  s("^(a)*$"c, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"c, 0, 300);
  s("a|b$"c, "bx"c, -1, -1);
  s("a$|b"c, "ab"c, 1, 2);
  s("\\."c, "a.b"c, 1, 2);
  s("\\t"c, "a	b"c, 1, 2);
  var a: int64 := alloc(8); var b: int64 := alloc(8);
  if (RegexSearchSpan("^a|b"c, "xb"c, a, b)) { melde("span"c, "^a|b"c, peek64(a), 1); } else { fehler += 1; }
  s("^(a)*$"c, fuell(5000, 97), 0, 5000);
  // Gruppen: die Werte aus Python re.
  melde("g1"c, "(a|ab)(c)"c, RegexSearch("(a|ab)(c)"c, "abc"c), 0);
  melde("n"c, "gruppen"c, RegexCaptureCount(), 3);
  melde("g1e"c, "gruppen"c, RegexCaptureEnd(1), 2);
  melde("g2s"c, "gruppen"c, RegexCaptureStart(2), 2);
  melde("flags-i"c, "[a-z]+"c, RegexSearchEx("[a-z]+"c, "12ABC"c, REGEX_FLAG_IGNORE_CASE), 2);
  melde("flags-i2"c, "A"c, RegexSearchEx("A"c, "xa"c, REGEX_FLAG_IGNORE_CASE), 1);
  melde("flags-ml"c, "^b$"c, RegexSearchEx("^b$"c, "a\nb\nc"c, REGEX_FLAG_MULTILINE), 2);
  melde("flags-anker"c, "b"c, RegexSearchEx("b"c, "ab"c, REGEX_FLAG_ANCHORED), -1);
  melde("atom"c, "[\\d]"c, atomMatches("[\\d]"c, 0, 55), 1);
  melde("atom-d"c, "[\\d]"c, atomMatches("[\\d]"c, 0, 100), 0);
  melde("matchHere"c, "ab*"c, matchHere("ab*"c, 0, "xabbc"c, 1), 4);
  r("a*"c, "bab"c, "-b-b-"c, 3);
  r(""c, "ab"c, "-a-b-"c, 3);
  r("b*"c, "abbc"c, "-a-c-"c, 3);
  r("x"c, "axbxc"c, "a-b-c"c, 2);
  r("z"c, "abc"c, "abc"c, 0);
  r("\\b"c, "ab cd"c, "-ab- -cd-"c, 4);
  r("^a"c, "aaa"c, "-aa"c, 1);
  r("a$"c, "aaa"c, "aa-"c, 1);
  var f: pchar := RegexReplaceAlloc("a*"c, "bab"c, "XYZ"c);
  melde("alloc"c, "a*"c, peek8(f as int64 + 10), 90);
  var d: pchar := alloc(64) as pchar;
  melde("ungueltig"c, "("c, RegexReplaceInto(d, "("c, "abc"c, "-"c), REGEX_ERR_PATTERN);
  melde("unveraendert"c, "("c, peek8(d as int64 + 2), 99);
  var out: int64 := alloc(80);
  melde("findall"c, "a*"c, RegexFindAll("a*"c, "bab"c, out, 10), 3);

  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 1000000; timeout 30 "$TMP/p")"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "$out" | head -30; echo "FAIL: rc=$rc (124 = Haenger)"; exit 1; }
echo "PASS"
