#!/usr/bin/env bash
# tests/std_html_3988_test.sh — #3988: std.html Unescape, StripTags, ValidateBalance
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "Unescape wie Python html.unescape" "$(cat <<'LYX'
import std.alloc;
import std.string;
import std.html;
fn U(s: pchar) { var o: pchar := alloc(200) as pchar; var n: int64 := Unescape(s, o); if (n != StrLen(o) || n > StrLen(s)) { PrintStr("LAENGE "); } PrintStr("["); PrintStr(o); PrintStr("]\n"); }
fn main(): int64 {
  U("&lt x"c); U("a &amp b"c); U("&#128512;"c); U("&#x1F600;"c); U("&#X41;"c); U("&#x;"c); U("&#abc;"c); U("&#xD800;"c); U("&#0;"c); U("&euro;"c); U("&copy;"c); U("&copy 1"c); U("&euro x"c); U("&apos"c); U("&foo;"c); U("&"c); U("&#"c); U("&#65"c); U("&#99999999999999999999;"c); U("a&quot;b&auml;&#228;&#x20AC;&hellip;"c); U("&#12a;"c); U("&&lt;;"c);
  var roh: pchar := "a<b>&\"c\"\'&lt;ä"c;
  var e: pchar := alloc(300) as pchar; var z: pchar := alloc(300) as pchar;
  Escape(roh, e); Unescape(e, z);
  if (StrEquals(z, roh)) { PrintStr("rundlauf\n"); }
  return 0;
}
LYX
)" "$(cat <<'OUT'
[< x]
[a & b]
[😀]
[😀]
[A]
[&#x;]
[&#abc;]
[�]
[�]
[€]
[©]
[© 1]
[&euro x]
[&apos]
[&foo;]
[&]
[&#]
[A]
[�]
[a"bää€…]
[a;]
[&<;]
rundlauf
OUT
)"

aus "StripTags und ValidateBalance" 'import std.alloc;
import std.string;
import std.html;
fn S(s: pchar) { var o: pchar := alloc(200) as pchar; StripTags(s, o); PrintStr("["); PrintStr(o); PrintStr("]\n"); }
fn V(s: pchar) { PrintInt(ValidateBalance(s)); PrintStr(" "); }
fn main(): int64 {
  S("1 < 2 and 3 > 2"c); S("<a href=\"x>y\">t</a>"c); S("<a title = '\''>'\''>u</a>"c); S("<!-- <x> > -->z"c); S("<!DOCTYPE html><p>v</p>"c); S("a <b"c); S("<p don'\''t>w</p>"c);
  V("<thead></thead>"c); V("<tbody></tbody>"c); V("<table></table>"c); V("<title>t</title>"c); V("<script></script>"c); V("<select></select>"c); V("<source></source>"c); V("<p></p>"c); PrintStr("\n");
  V("<strong>"c); V("<image>"c); V("<span>"c); V("<tr>"c); PrintStr("\n");
  V("<br>"c); V("<IMG>"c); V("<input>"c); V("<source>"c); V("<track>"c); V("<param>"c); V("<embed>"c); V("<hr>"c); V("<meta>"c); V("<link>"c); V("<area>"c); V("<base>"c); V("<col>"c); V("<wbr>"c); V("<!-- <p> > <p> -->"c); V("<a t=\">\"></a>"c); PrintStr("\n");
  return 0;
}' "[1 < 2 and 3 > 2]
[t]
[u]
[z]
[v]
[a ]
[w]
0 0 0 0 0 0 0 0 
1 1 1 1 
0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 "

ende
