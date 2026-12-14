#!/usr/bin/env bash
# #3188 Log2F64, #3129 SortInt64, #3120 QBool.Observe, #3095 IBAN, #3189 ISBN.
. "$(dirname "$0")/lib/s1_kopf.sh"

cat > "$TMP/math.lyx" <<'L'
unit math;
import std.math;
fn w(n: pchar, v: bool) { PrintStr(n); if (v) { PrintLn("=1"c); } else { PrintLn("=0"c); } }
fn main(): int64 {
  var nl: f64 := 0.0;
  var inf: f64 := 1.0 / nl;
  var nan: f64 := nl / nl;
  var a: f64 := Log2F64(nl);
  w("null"c, a < -1000000.0 && a - a != 0.0);
  var b: f64 := Log2F64(-1.0);
  w("negativ"c, b != b);
  var c: f64 := Log2F64(nan);
  w("nan"c, c != c);
  var d: f64 := Log2F64(inf);
  w("inf"c, d > 1000000.0);
  var e: f64 := LogF64(inf);
  w("loginf"c, e > 1000000.0);
  var f: f64 := Log2F64(8.0);
  w("acht"c, f > 2.999999 && f < 3.000001);
  return 0;
}
L
if baue math; then
  lauf math
  soll math "null=1"    "Log2F64(0) = -inf"
  soll math "negativ=1" "Log2F64(-1) = NaN"
  soll math "nan=1"     "Log2F64(NaN) = NaN"
  soll math "inf=1"     "Log2F64(+inf) = +inf"
  soll math "loginf=1"  "LogF64(+inf) = +inf"
  soll math "acht=1"    "Log2F64(8) = 3"
fi

cat > "$TMP/sort.lyx" <<'L'
unit sort;
import std.sort;
import std.alloc;
import std.time;
var zeit: int64;
fn pruefe(n: pchar, anzahl: int64, art: int64) {
  var a: int64 := alloc(anzahl * 8);
  var i: int64 := 0;
  var x: int64 := 12345;
  var summe: int64 := 0;
  while (i < anzahl) {
    x := (x * 1103515245 + 12345) & 2147483647;
    var v: int64 := 7;
    if (art == 1) { v := (x >> 7) - 1000000; }
    if (art == 2) { v := (x >> 16) & 3; }
    if (art == 3) { v := anzahl - i; }
    poke64(a + i * 8, v);
    summe += v;
    i += 1;
  }
  var t0: int64 := NowUs();
  SortInt64(a, anzahl);
  zeit := NowUs() - t0;
  var geordnet: int64 := 1;
  var s2: int64 := 0;
  i := 0;
  while (i < anzahl) {
    if (i > 0) { if (peek64(a + i * 8 - 8) > peek64(a + i * 8)) { geordnet := 0; } }
    s2 += peek64(a + i * 8);
    i += 1;
  }
  PrintStr(n); PrintStr("="c);
  if (geordnet == 1 && s2 == summe) { PrintLn("1"c); } else { PrintLn("0"c); }
}
fn main(): int64 {
  pruefe("gleich"c, 100000, 0);
  pruefe("zufall"c, 100000, 1);
  var tz: int64 := 1000000000;
  var tg: int64 := 1000000000;
  var r: int64 := 0;
  while (r < 5) {
    pruefe("zufall_t"c, 100000, 1);
    if (zeit < tz) { tz := zeit; }
    pruefe("gleich_t"c, 100000, 0);
    if (zeit < tg) { tg := zeit; }
    r += 1;
  }
  PrintStr("verhaeltnis="c);
  if (tg <= tz * 4 + 20000) { PrintLn("1"c); } else { PrintLn(IntToStr(tg)); }
  pruefe("wenige"c, 100000, 2);
  pruefe("fallend"c, 100000, 3);
  pruefe("klein"c, 7, 1);
  pruefe("eins"c, 1, 1);
  return 0;
}
L
if baue sort; then
  # Kleiner Stack: die alte Rekursion je Element faellt hier mit SIGSEGV.
  ( cd "$TMP" && ulimit -s 1024 && ulimit -v 2000000 && timeout 30 ./sort ) >"$TMP/sort.out" 2>&1
  rc=$?; [ $rc = 0 ] && ok "SortInt64 bei 1 MiB Stack" || nok "SortInt64 bei 1 MiB Stack: rc=$rc"
  soll sort "verhaeltnis=1" "gleiche Werte nicht langsamer als Zufall (Faktor 4)"
  for f in gleich zufall wenige fallend klein eins; do soll sort "$f=1" "SortInt64 $f: geordnet, Summe erhalten"; done
fi

cat > "$TMP/qbool.lyx" <<'L'
unit qbool;
import std.qbool;
fn zaehle(n: pchar, p: f64, unten: int64, oben: int64) {
  var q: QBool := QBoolNew(p);
  var i: int64 := 0;
  var z: int64 := 0;
  while (i < 10000) { if (Observe(q)) { z += 1; } i += 1; }
  PrintStr(n); PrintStr("="c);
  if (z >= unten && z <= oben) { PrintLn("1"c); } else { PrintLn(IntToStr(z)); }
}
fn main(): int64 {
  RandomSeed(12345);
  zaehle("p10"c, 0.1, 850, 1150);
  zaehle("p50"c, 0.5, 4800, 5200);
  zaehle("p90"c, 0.9, 8850, 9150);
  return 0;
}
L
if baue qbool; then
  lauf qbool
  for p in p10 p50 p90; do soll qbool "$p=1" "Observe folgt der Wahrscheinlichkeit ($p)"; done
fi

cat > "$TMP/pruef.lyx" <<'L'
unit pruef;
import std.validate.iban;
import std.validate.isbn;
fn i(n: pchar, s: pchar) { PrintStr(n); PrintStr("="c); PrintLn(IntToStr(IBANValidate(s))); }
fn z(n: pchar, r: int64) {
  PrintStr(n); PrintStr("="c);
  if (r == 0) { PrintLn("0"c); } else { PrintLn(r as pchar); }
}
fn main(): int64 {
  z("ohne"c, ISBN13Format("9783866801929"c));
  PrintStr("fehlt="c); PrintLn(IntToStr(ISBNBereicheLaden("gibtsnicht.xml"c)));
  PrintStr("muell="c); PrintLn(IntToStr(ISBNBereicheLaden("muell.xml"c)));
  PrintStr("regeln="c); PrintLn(IntToStr(ISBNBereicheLaden("bereiche.xml"c)));
  i("BI"c, "BI4210000100010000332045181"c);
  i("NI"c, "NI45BAPR00000013000003558124"c);
  i("MT"c, "MT84MALT011000012345MTLCAST001S"c);
  i("LC"c, "LC55HEMM000100010012001200023015"c);
  i("DE"c, "DE89370400440532013000"c);
  i("XX"c, "XX89370400440532013000"c);
  z("de13"c, ISBN13Format("9783866801929"c));
  z("de10"c, ISBN10Format("3866801920"c));
  z("us10"c, ISBN10Format("0306406152"c));
  z("fr13"c, ISBN13Format("9791090636071"c));
  z("qa10"c, ISBN10Format("9992158107"c));
  z("frei"c, ISBN13Format("9786999999999"c));
  z("kurz"c, ISBN13Format("12345"c));
  return 0;
}
L
# Eigene Probedaten im Format der RangeMessage -- nur die Bereiche, die hier
# geprueft werden.
regel() { printf '<Rule><Range>%s</Range><Length>%s</Length></Rule>' "$1" "$2"; }
satz()  { local p="$1"; shift; printf '<Group><Prefix>%s</Prefix><Rules>' "$p"; while [ $# -gt 1 ]; do regel "$1" "$2"; shift 2; done; printf '</Rules></Group>\n'; }
{
  satz 978 0000000-5999999 1 6000000-6499999 3 9990000-9999999 5
  satz 979 1000000-1299999 2
  satz 978-0 2000000-6999999 3
  satz 978-3 8500000-8999999 5
  satz 979-10 9000000-9759999 5
  satz 978-99921 0000000-7999999 2
} >"$TMP/bereiche.xml"
echo "<html>nicht die Datei</html>" >"$TMP/muell.xml"
if baue pruef; then
  lauf pruef
  soll pruef "ohne=0"     "ohne geladene Bereiche wird nichts geraten"
  soll pruef "fehlt=-1"   "fehlende Bereichsdatei wird gemeldet"
  soll pruef "muell=-2"   "Datei ohne Regeln wird gemeldet"
  soll pruef "regeln=8"   "Regeln geladen"
  for l in BI NI MT LC DE; do soll pruef "$l=0" "IBAN $l gueltig"; done
  soll pruef "XX=4" "unbekanntes Land wird gemeldet"
  soll pruef "de13=978-3-86680-192-9" "ISBN-13 deutsch"
  soll pruef "de10=3-86680-192-0"     "ISBN-10 deutsch"
  soll pruef "us10=0-306-40615-2"     "ISBN-10 englisch"
  soll pruef "fr13=979-10-90636-07-1" "ISBN-13 979-Praefix"
  soll pruef "qa10=99921-58-10-7"     "ISBN-10 fuenfstellige Gruppe"
  soll pruef "frei=0"                 "nicht vergebener Bereich"
  soll pruef "kurz=0"                 "falsche Laenge"
fi
ende
