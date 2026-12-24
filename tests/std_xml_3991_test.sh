#!/usr/bin/env bash
# tests/std_xml_3991_test.sh — #3991: std.xml IsValid, CountElements, XMLToArray, WriteElement, ArrayToXML
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/std_aus.sh"

aus "IsValid beide Seiten" 'import std.io;
import std.string;
import std.xml;
fn V(s: pchar) { if (IsValid(s)) { PrintStr("t"); } else { PrintStr("f"); } }
fn main(): int64 {
  V("<a\nx=\"1\"></a>"c); V("<a\tx=\"1\">t</a>"c); V("<a></a\n>"c); V("<a/><!-- c > d -->"c);
  V("<!DOCTYPE a [<!ELEMENT a EMPTY> <!-- ]> -->]><a/>"c); V("<a x=\"1\"></a>"c); V("<a x=\"1>2\"></a>"c);
  V("<a><![CDATA[</b>]]></a>"c); V("<a x = \"b/>c\"></a>"c); V("<?xml version=\"1.0\"?><a/>"c);
  PrintStr(" ");
  V("<a><b></a></b>"c); V("<a>"c); V("<a/><b/>"c); V("<a/>x"c); V("<a></a x>"c); V("<a/><!-- c"c); V("<![CDATA[x]]><a/>"c); V("<!DOCTYPE a [<!ELEMENT a EMPTY>"c); V("x<a/>"c);
  PrintStr("\n"); return 0;
}' "tttttttttt fffffffff"

aus "CountElements, XMLToArray, WriteElement" 'import std.alloc;
import std.string;
import std.xml;
fn main(): int64 {
  PrintInt(CountElements("<a><!-- <b> --></a>"c)); PrintInt(CountElements("<a><![CDATA[<b>]]></a>"c));
  PrintInt(CountElements("<é/>"c)); PrintInt(CountElements("<a><b/>3 < 5</a>"c)); PrintStr(" ");
  var o: pchar := alloc(400) as pchar;
  PrintInt(XMLToArray("<a><!-- c --><b>1</b></a>"c, o, 400));
  PrintInt(XMLToArray("<!-- v --><a><b>1</b><!-- c --><c>2</c></a><!-- n -->"c, o, 400));
  PrintInt(XMLToArray("<a><![CDATA[x]]></a>"c, o, 400));
  PrintInt(XMLToArray("<a>x<!-- c -->y</a>"c, o, 400));
  PrintStr(" ");
  var w: int64 := alloc(64); var i: int64 := 0; while (i < 60) { poke8(w + i, 88); i += 1; } poke8(w + 60, 0);
  PrintInt(WriteElement(w as pchar, "br"c, 0 as pchar, 0, 0 as pchar, 0)); PrintStr(" "); PrintInt(StrLen(w as pchar));
  PrintStr("\n"); return 0;
}' "1112 1200 6 6"

aus "ArrayToXML wohlgeformt, Rundlauf stabil" 'import std.alloc;
import std.string;
import std.xml;
fn main(): int64 {
  var e: pchar := alloc(100) as pchar; var o: pchar := alloc(400) as pchar;
  CreateArrayEntry("a"c, "1 < 2 & </a><x/> &lt; &#38; &foo;"c, e, 100);
  ArrayToXML(e, o);
  PrintStr(o); PrintStr("\n");
  if (IsValid(o)) { PrintStr("gueltig "); }
  var e2: pchar := alloc(200) as pchar; var o2: pchar := alloc(400) as pchar;
  XMLToArray(o, e2, 200); ArrayToXML(e2, o2);
  if (StrEquals(o, o2)) { PrintStr("stabil\n"); } else { PrintStr(o2); }
  return 0;
}' "<a>1 &lt; 2 &amp; &lt;/a&gt;&lt;x/&gt; &lt; &#38; &amp;foo;</a>
gueltig stabil"

ende
