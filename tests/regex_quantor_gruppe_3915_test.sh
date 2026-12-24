#!/usr/bin/env bash
# tests/regex_quantor_gruppe_3915_test.sh — #3915: Quantoren auf Gruppen enden und liefern wie Python re.
# Der timeout macht einen Rueckfall rot statt haengend.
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
  s("(a|b)*"c, "xx"c, 0, 0);
  s("(a|b)*c"c, "ababc"c, 0, 5);
  s("(a+)*b"c, "aaab"c, 0, 4);
  s("(a*)*b"c, "ac"c, -1, -1);
  s("^(a|bc)*$"c, "abc"c, 0, 3);
  s("a*"c, "aaa"c, 0, 3);
  s("(ab)?c"c, "abc"c, 0, 3);
  s("(ab)?c"c, "xc"c, 1, 2);
  s("(a|bc)+d"c, "abcad"c, 0, 5);
  s("((a|b)*c)+d"c, "abcbcd"c, 0, 6);
  s("(x(y|z)*)*w"c, "xyzxw"c, 0, 5);
  s("(a|b)?(c|d)+e"c, "bcde"c, 0, 4);
  s("(|a)*b"c, "ab"c, 0, 2);
  s("(a+)*b"c, fuell(40, 97), -1, -1);

  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 1000000; timeout 30 "$TMP/p")"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "$out" | head -30; echo "FAIL: rc=$rc (124 = Haenger)"; exit 1; }
echo "PASS"
