#!/usr/bin/env bash
# tests/regex_kompiliert_3981_test.sh — #3981: erste Alternative, {n}, lazy, langer Text in der kompilierten API;
# nicht unterstuetzte Syntax wird abgelehnt.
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

pub fn main(): int64 {
  s("a|b|c"c, "a"c, 0, 1);
  s("a|b|c"c, "b"c, 0, 1);
  s("a|b|c"c, "c"c, 0, 1);
  s("a|b|c|d"c, "zzd"c, 2, 3);
  s("a|b|c|d"c, "a"c, 0, 1);
  s("x|a|b|c"c, "zzc"c, 2, 3);
  s("(ab){2}"c, "abab"c, 0, 4);
  s("a{2}"c, "aa"c, 0, 2);
  s("a+?"c, "aaa"c, 0, 1);
  s("[\\d]+"c, "a12d"c, 1, 3);
  s("^a|b|c$"c, "xxc"c, 2, 3);
  s("(a|b|c)d"c, "cd"c, 0, 2);
  var lang: pchar := fuell(100000, 97);
  s("^a*a$"c, fuell(200, 97), 0, 200);
  s("^a*a$"c, fuell(400, 97), 0, 400);
  s("^a*a$"c, lang, 0, 100000);
  s("^(a|a)*$"c, lang, 0, 100000);
  s("^(a|a)*b$"c, lang, -1, -1);
  e("a{3,2}"c); e("a**"c); e("*a"c); e("(a"c); e("a)"c); e("[a"c); e("(?=a)"c); e("\\1"c); e("a\\"c); e("^*"c); e("a{2000}"c); e("[z-a]"c);
  e("[]"c); e("[^]"c); e("[]a]"c);
  // Grenze der Besucht-Menge: 1000 Verzweigungen x 2,2 Mio. Zeichen.
  melde("limit"c, "a{0,1000}b"c, RegexSearch("a{0,1000}b"c, fuell(2200000, 97)), REGEX_ERR_LIMIT);
  // 16 Gruppen: die Muster-API trifft, RegexCompile lehnt ab.
  var viele: pchar := "(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)"c;
  melde("gruppen16"c, "muster"c, RegexSearch(viele, "aaaaaaaaaaaaaaaa"c), 0);
  melde("gruppen16"c, "compile"c, RegexCompile(viele, alloc(20000) as pchar, 20000), 0);
  melde("anker-ml"c, "^b"c, RegexSearchEx("^b"c, "a\nb"c, REGEX_FLAG_ANCHORED | REGEX_FLAG_MULTILINE), 2);
  melde("anker-ml2"c, "b"c, RegexSearchEx("b"c, "a\nb"c, REGEX_FLAG_ANCHORED | REGEX_FLAG_MULTILINE), -1);
  // Ein fremdes oder altes Programm ist ein Fehler, kein "kein Treffer".
  melde("RX1"c, "programm"c, RegexSearchCompiled("RX1........................"c, 20, "a"c), REGEX_ERR_PATTERN);

  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 1000000; timeout 60 "$TMP/p")"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "$out" | head -30; echo "FAIL: rc=$rc (124 = Haenger)"; exit 1; }
echo "PASS"
