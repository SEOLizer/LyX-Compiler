#!/usr/bin/env bash
# tests/url_zerlegung_3982_test.sh — #3982: Port, Schema und Host aus einer gemeinsamen Zerlegung.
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
  Z(GetPort("http://h/"c));
  Z(GetPort("https://h/"c));
  Z(GetPort("HTTPS://h/"c));
  Z(GetPort("wss://h/"c));
  Z(GetPort("ws://h/"c));
  Z(GetPort("ftp://h/"c));
  Z(GetPort("http://h:/x"c));
  Z(GetPort("http://h:99999/"c));
  Z(GetPort("http://h:8x/"c));
  Z(GetPort("http://h:65535/"c));
  Z(GetPort("http://[::1]:8080/x"c));
  Z(GetPort("https://[::1]/"c));
  Z(GetPort("https://u:p@h.com:8443/a"c));
  Z(GetPort("h:81/x"c));
  Z(GetPort("//g:90/x"c));
  T(GetScheme("example.com//path"c));
  T(GetHostname("example.com//path"c));
  T(GetPath("example.com//path"c));
  T(GetScheme("/a//b"c));
  T(GetHostname("/a//b"c));
  T(GetScheme("a@b.com//x"c));
  T(GetHostname("http://example.com?x=a@b.com"c));
  T(GetHostname("http://example.com#a@b"c));
  T(GetHostname("http://[::1]:8080/x"c));
  T(GetPath("http://[::1]:8080/x"c));
  T(GetHostname("http://u@p@host/"c));
  T(GetUsername("http://u:x@p@host/"c));
  T(GetPassword("http://u:x@p@host/"c));
  T(GetUsername("http://example.com?x=a@b.com"c));
  T(GetHostname("//g/x"c));
  T(GetPath("http://h?q=/a"c));
  T(GetQuery("http://h?q=/a"c));
  T(GetFragment("http://h/#f"c));
  T(GetScheme("svn+ssh://h/"c));
  var b: pchar := alloc(600) as pchar;
  var w: int64 := b as int64;
  var k: int64 := 0; while (k < 600) { poke8(w + k, 170); k := k + 1; }
  Z(Parse("https://u:p@h.com:8080/x?y#z"c, b, URL_PARSE_SIZE - 1)); Z(peek8(w)); Z(peek8(w + 512));
  Z(Parse("https://u:p@h.com:8080/x?y#z"c, b, URL_PARSE_SIZE)); T(b); T((w + URL_PARSE_HOST) as pchar); Z(peek64(w + URL_PARSE_PORT));
  var heil: int64 := 1; k := URL_PARSE_SIZE; while (k < 600) { if (peek8(w + k) != 170) { heil := 0; } k := k + 1; }
  Z(heil);
  Z(Parse("https://h/"c, b, 600)); Z(peek64(w + URL_PARSE_PORT));
  var lang: int64 := alloc(400); var i: int64 := 0;
  while (i < 300) { poke8(lang + i, 97); i := i + 1; }
  poke8(lang + 300, 0);
  Z(Parse(lang as pchar, b, 600));
  // #4053: IPv6-Hosts werden geklammert, andere nicht; beides zurueckgelesen.
  T(URLBuild("http"c, "::1"c, 8080, "/x"c, ""c, ""c));
  T(URLBuild("http"c, "[fe80::1]"c, 0, ""c, ""c, ""c));
  T(URLBuild("http"c, "h.de"c, 81, ""c, ""c, ""c));
  Z(Build("https"c, "2001:db8::2"c, 443, "/y"c, b)); T(b);
  T(GetHostname(URLBuild("http"c, "::1"c, 8080, "/x"c, ""c, ""c)));
  Z(GetPort(URLBuild("http"c, "::1"c, 8080, "/x"c, ""c, ""c)));
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 30 "$TMP/p")"; rc=$?
soll="$(cat <<'SOLL'
80
443
443
443
80
21
80
-1
-1
65535
8080
443
8443
81
90
[]
[example.com]
[//path]
[]
[]
[]
[example.com]
[example.com]
[::1]
[/x]
[host]
[u]
[x@p]
[]
[g]
[]
[q=/a]
[f]
[svn+ssh]
0
170
170
1
[https]
[h.com]
8080
1
1
443
0
[http://[::1]:8080/x]
[http://[fe80::1]]
[http://h.de:81]
27
[https://[2001:db8::2]:443/y]
[::1]
8080
SOLL
)"
[ "$rc" = 0 ] && [ "$out" = "$soll" ] || { diff <(echo "$soll") <(echo "$out"); echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
