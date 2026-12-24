#!/usr/bin/env bash
# tests/url_rfc3986_3983_test.sh — #3983: URLResolve (RFC 3986 §5.4), PercentDecode, Query-Parameter.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.url;

fn T(s: pchar) { PrintStr("["c); PrintStr(s); PrintStr("]\n"c); }
fn Z(n: int64) { PrintInt(n); PrintStr("\n"c); }
pub fn main(): int64 {
  T(URLResolve("http://a/b/c/d;p?q"c, "g:h"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "./g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g/"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "/g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "//g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "?y"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g?y"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "#s"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g#s"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g?y#s"c));
  T(URLResolve("http://a/b/c/d;p?q"c, ";x"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g;x"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g;x?y#s"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "."c));
  T(URLResolve("http://a/b/c/d;p?q"c, "./"c));
  T(URLResolve("http://a/b/c/d;p?q"c, ".."c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../.."c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../../"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../../g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../../../g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "../../../../g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "/./g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "/../g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g."c));
  T(URLResolve("http://a/b/c/d;p?q"c, ".g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g.."c));
  T(URLResolve("http://a/b/c/d;p?q"c, "..g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "./../g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "./g/."c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g/./h"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g/../h"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g;x=1/./y"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g;x=1/../y"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g?y/./x"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g?y/../x"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g#s/./x"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "g#s/../x"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "http:g"c));
  T(URLResolve("http://a/b/c/d;p?q"c, "a//b"c));
  T(URLResolve("http://a/b/c/d;p?q"c, ""c));
  T(URLResolve("http://a"c, "g"c));
  T(URLPercentDecode("a+b"c));
  T(URLPercentDecode("x%zzy"c));
  T(URLPercentDecode("ab%4"c));
  T(URLPercentDecode("ab%"c));
  T(URLPercentDecode("100%"c));
  T(URLPercentDecode("%41%2b%20"c));
  T(URLPercentDecode(URLPercentEncode("a b+c%/?&="c)));
  Z(HasQueryParam("a&b=1"c, "a"c) as int64);
  Z(HasQueryParam("a&b=1"c, "b"c) as int64);
  Z(HasQueryParam("ab=1"c, "a"c) as int64);
  Z(HasQueryParam("x=1&a"c, "a"c) as int64);
  Z(HasQueryParam(""c, "a"c) as int64);
  T(GetQueryParam("a&b=1"c, "a"c));
  T(GetQueryParam("a&b=1"c, "b"c));
  T(URLQuerySet("http://h/p?"c, "a"c, "1"c));
  T(URLQuerySet("http://h/p?x=1&"c, "a"c, "1"c));
  T(URLQuerySet("http://h/p?a&b=2"c, "a"c, "1"c));
  T(URLQuerySet("http://h/p?a"c, "a"c, "1"c));
  T(URLQuerySet("http://h/p?a=9#f"c, "a"c, "1"c));
  T(URLQuerySet("http://h/p?x=1"c, "a"c, "1"c));
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 30 "$TMP/p")"; rc=$?
soll="$(cat <<'SOLL'
[g:h]
[http://a/b/c/g]
[http://a/b/c/g]
[http://a/b/c/g/]
[http://a/g]
[http://g]
[http://a/b/c/d;p?y]
[http://a/b/c/g?y]
[http://a/b/c/d;p?q#s]
[http://a/b/c/g#s]
[http://a/b/c/g?y#s]
[http://a/b/c/;x]
[http://a/b/c/g;x]
[http://a/b/c/g;x?y#s]
[http://a/b/c/]
[http://a/b/c/]
[http://a/b/]
[http://a/b/]
[http://a/b/g]
[http://a/]
[http://a/]
[http://a/g]
[http://a/g]
[http://a/g]
[http://a/g]
[http://a/g]
[http://a/b/c/g.]
[http://a/b/c/.g]
[http://a/b/c/g..]
[http://a/b/c/..g]
[http://a/b/g]
[http://a/b/c/g/]
[http://a/b/c/g/h]
[http://a/b/c/h]
[http://a/b/c/g;x=1/y]
[http://a/b/c/y]
[http://a/b/c/g?y/./x]
[http://a/b/c/g?y/../x]
[http://a/b/c/g#s/./x]
[http://a/b/c/g#s/../x]
[http:g]
[http://a/b/c/a//b]
[http://a/b/c/d;p?q]
[http://a/g]
[a+b]
[x%zzy]
[ab%4]
[ab%]
[100%]
[A+ ]
[a b+c%/?&=]
1
1
0
1
0
[]
[1]
[http://h/p?a=1]
[http://h/p?x=1&a=1]
[http://h/p?a=1&b=2]
[http://h/p?a=1]
[http://h/p?a=1#f]
[http://h/p?x=1&a=1]
SOLL
)"
[ "$rc" = 0 ] && [ "$out" = "$soll" ] || { diff <(echo "$soll") <(echo "$out"); echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
