#!/usr/bin/env bash
# tests/ifc_zusammenfassung_3714_test.sh -- Funktionszusammenfassungen innerhalb einer Unit (#3714).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
leck helfer_senke 'import std.net.http;
fn sende(s: pchar) { HTTPPost("h"c, "/"c, s as int64, 1); }
fn main(): int64 { var p: Geheim := "g"c; sende(p); return 0; }'
# Demofall §18: Passwort ueber Hilfsfunktionen an den Netzwerkclient.
leck demo 'import std.net.http;
fn raus(s: pchar) { HTTPPost("h"c, "/"c, s as int64, 1); }
fn melde(s: pchar) { raus(s); }
fn main(): int64 { var p: Geheim := "g"c; melde(p); return 0; }'
im_bericht demo_pfad 'Pfad:   p (Zeile'
im_bericht demo_hilfsfunktion '-> melde (Zeile'
rein oeffentlich 'fn sag(s: pchar) { PrintLn(s); }
fn main(): int64 { var p: Geheim := "g"c; sag("x"c); return 0; }'
rein nicht_benutzt 'fn nimm(a: pchar, b: pchar) { PrintLn(b); }
fn main(): int64 { var p: Geheim := "g"c; nimm(p, "x"c); return 0; }'
leck rueckgabe 'fn durch(s: pchar): pchar { return StrConcat("x"c, s); }
fn main(): int64 { var p: Geheim := "g"c; PrintLn(durch(p)); return 0; }'
rein rueckgabe_oeffentlich 'fn fest(s: pchar): pchar { return "x"c; }
fn main(): int64 { var p: Geheim := "g"c; PrintLn(fest(p)); return 0; }'
leck ref_param 'type R = struct { s: pchar; };
fn leg(ref d: R, s: pchar) { var n: R; n.s := s; d := n; }
fn main(): int64 { var p: Geheim := "g"c; var a: R; leg(a, p); PrintLn(a.s); return 0; }'
leck modulvariable 'var g: pchar := "x"c;
fn merke(s: pchar) { g := s; }
fn zeige() { PrintLn(g); }
fn main(): int64 { var p: Geheim := "g"c; merke(p); zeige(); return 0; }'
leck feld 'type W = struct { s: pchar; };
fn leg(ref w: W, s: pchar) { w.s := s; }
fn main(): int64 { var p: Geheim := "g"c; var w: W; leg(w, p); PrintLn(w.s); return 0; }'
leck zeiger_param 'fn leg(d: int64[4], v: int64) { d[1] := v; }
fn main(): int64 { var z: Zahl := 7; var f: int64[4]; leg(f, z); PrintInt(f[2]); return 0; }'
# Rekursion (direkt und gegenseitig) terminiert.
leck rekursion 'fn a(s: pchar, n: int64) { if (n > 0) { b(s, n - 1); } }
fn b(s: pchar, n: int64) { if (n > 0) { a(s, n - 1); } PrintLn(s); }
fn main(): int64 { var p: Geheim := "g"c; a(p, 3); return 0; }'
# Lange Kette in unguenstiger Reihenfolge: kein Rundendeckel.
kette='fn h0(s: pchar) { PrintLn(s); }'
for i in $(seq 1 40); do kette="fn h$i(s: pchar) { h$((i-1))(s); }
$kette"; done
leck kette40 "$kette
fn main(): int64 { var p: Geheim := \"g\"c; h40(p); return 0; }"
# Benannte Argumente: die Stelle ist nicht der Parameter.
leck benannt 'fn f(a: pchar, b: pchar) { PrintLn(a); }
fn main(): int64 { var p: Geheim := "g"c; f(b: "x"c, a: p); return 0; }'
# Eine Interface-Signatur ohne Rumpf erklaert nichts fuer wirkungslos.
offen nur_signatur 'type I = interface { fn sag(s: pchar); };
fn ruf(i: I, s: pchar) { i.sag(s); }
fn main(): int64 { var p: Geheim := "g"c; var i: I; ruf(i, p); return 0; }'
exit $FAIL
