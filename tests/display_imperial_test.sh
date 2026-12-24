#!/usr/bin/env bash
# tests/display_imperial_test.sh — imperiale Einheiten in std.units und die
# Anzeige-/Druckmasse in std.display.
#
# WAS HIER GEMESSEN WIRD UND WARUM SO
#
# std.units fuehrt Umrechnungen als utype-FAKTOR, nicht als Funktion. Ein
# falscher Faktor uebersetzt fehlerfrei und rechnet still daneben — genau der
# Befund aus #1953, wo `deg` mit 0.017453 ueber 360 Grad um 0.0012 rad
# danebenlag. Geprueft wird deshalb der WERT gegen die Definition
# (1 acre == 4840 sqyd, 1 lbf == lb * gee, 1 psi == lbf/sqin), nicht die
# Uebersetzbarkeit.
#
# Dazu der Deckel des Schemas: der Faktor ist ein Bruch aus int64 mit
# hoechstens 14 Nachkommastellen. pt, pc und twip sind periodisch und darum
# gekuerzt; der Test belegt, dass die Kuerzung ueber eine praxisnahe Menge
# (1000 pt) unter 1e-9 bleibt, statt sie nur zu behaupten.
#
# std.display rechnet Pixel um und verlangt dafuer dpi. Ein Pixel ohne
# Auflaesung IST keine Laenge; eine Fassung mit festem Faktor waere derselbe
# Fehler wie Celsius als utype (#1953). Darum messen wir BEIDE Seiten: dass
# gueltige dpi die richtige Zahl liefern UND dass ungueltige (0, negativ, NaN)
# NaN liefern statt eines plausiblen Werts (CLAUDE.md, "Stiller Default";
# "Beide Seiten messen" aus #1823). Ein Test nur auf die gueltige Seite waere
# auch von einer Fassung erfuellt, die jede Eingabe durchlaesst.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# Grenze fuer den Compileraufruf: ein Endlosfall soll den Test rot machen,
# nicht die Maschine (#1294).
lyxc_run() { ( ulimit -v $(( 4 * 1024 * 1024 )); timeout 120 "$LYXC" "$@" ); }

out() { # name, quelltext, erwartete ausgabe
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if ! ( cd "$ROOT" && lyxc_run --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" ) >/dev/null 2>&1; then
    echo "FAIL $1: uebersetzt nicht"; FAIL=$((FAIL+1)); return
  fi
  got="$(timeout 10 "$TMP/c" 2>&1)"; rc=$?
  if [ "$rc" -ge 128 ]; then echo "FAIL $1: ABSTURZ (rc=$rc)"; FAIL=$((FAIL+1)); return; fi
  if [ "$got" = "$3" ]; then echo "PASS $1"; PASS=$((PASS+1))
  else echo "FAIL $1: '$got' erwartet '$3'"; FAIL=$((FAIL+1)); fi
}

rejects() { # name, quelltext, erwartete meldung
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  got=$( cd "$ROOT" && lyxc_run --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" 2>&1 )
  if ! echo "$got" | grep >/dev/null -c "$3"; then
    echo "FAIL $1: nicht abgewiesen — '$(echo "$got" | grep -iE 'error' | head -1)'"; FAIL=$((FAIL+1)); return
  fi
  if [ -f "$TMP/c" ]; then
    echo "FAIL $1: gemeldet, aber trotzdem uebersetzt"; FAIL=$((FAIL+1)); return
  fi
  echo "PASS $1 (abgewiesen)"; PASS=$((PASS+1))
}

U='import std.io;
import std.units;'
D='import std.io;
import std.units;
import std.display;'

echo "--- std.units: imperiale Laengen gegen ihre Definition ---"

out "1 yd sind 3 ft" "$U
fn main(): int64 {
    var a: yd := 1;
    var b: ft := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '3.000000'

out "1 mil ist ein Tausendstel Zoll" "$U
fn main(): int64 {
    var a: inch := 1;
    var b: mil := a;
    PrintLn(FloatToStr(b as f64, 1));
    return 0;
}" '1000.0'

out "1 mi sind 1760 yd" "$U
fn main(): int64 {
    var a: mi := 1;
    var b: yd := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '1760.0000'

echo "--- std.units: Flaeche ---"

# 1 acre ist per Definition 4840 Quadratyard. Ein gerundeter Faktor
# (4046.86) waere hier mit 4840.0002 sichtbar.
out "1 acre sind 4840 sqyd" "$U
fn main(): int64 {
    var a: acre := 1;
    var b: sqyd := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '4840.0000'

out "1 sqft sind 144 sqin" "$U
fn main(): int64 {
    var a: sqft := 1;
    var b: sqin := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '144.000000'

out "1 sqmi sind 640 acre" "$U
fn main(): int64 {
    var a: sqmi := 1;
    var b: acre := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '640.0000'

out "1 ha sind 10000 m2" "$U
fn main(): int64 {
    var a: ha := 1;
    var b: m2 := a;
    PrintLn(FloatToStr(b as f64, 1));
    return 0;
}" '10000.0'

echo "--- std.units: Volumen, US gegen imperial ---"

out "1 cuft sind 1728 cuin" "$U
fn main(): int64 {
    var a: cuft := 1;
    var b: cuin := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '1728.0000'

out "1 galUS sind 231 cuin" "$U
fn main(): int64 {
    var a: galUS := 1;
    var b: cuin := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '231.0000'

out "1 galUS sind 3,785412 Liter" "$U
fn main(): int64 {
    var a: galUS := 1;
    var b: l := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '3.785412'

# Die US-Gallone und die imperiale Gallone sind VERSCHIEDEN. Wer beide
# dieselbe Zahl geben laesst, hat den haeufigsten Umrechnungsfehler
# ueberhaupt eingebaut; der Unterschied sind 20 Prozent.
out "1 galUK sind 4,546090 Liter" "$U
fn main(): int64 {
    var a: galUK := 1;
    var b: l := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '4.546090'

out "galUS ist nicht galUK" "$U
fn main(): int64 {
    var a: galUK := 1;
    var b: galUS := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '1.200950'

out "1 galUS sind 128 flozUS" "$U
fn main(): int64 {
    var a: galUS := 1;
    var b: flozUS := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '128.000'

out "1 galUK sind 160 flozUK" "$U
fn main(): int64 {
    var a: galUK := 1;
    var b: flozUK := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '160.000'

out "1 bbl sind 42 galUS" "$U
fn main(): int64 {
    var a: bbl := 1;
    var b: galUS := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '42.0000'

echo "--- std.units: Masse ---"

out "1 st sind 14 lb" "$U
fn main(): int64 {
    var a: st := 1;
    var b: lb := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '14.000000'

out "1 tonUS sind 2000 lb" "$U
fn main(): int64 {
    var a: tonUS := 1;
    var b: lb := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '2000.0000'

out "1 tonUK sind 2240 lb" "$U
fn main(): int64 {
    var a: tonUK := 1;
    var b: lb := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '2240.0000'

out "1 lb sind 7000 gr" "$U
fn main(): int64 {
    var a: lb := 1;
    var b: gr := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '7000.000'

echo "--- std.units: Kraft, Energie, Druck ---"

# 1 lbf ist die Gewichtskraft eines Pfunds bei Normschwere, also
# lb * gee. Das rechnet der Test NACH, statt den Faktor abzuschreiben.
out "1 lbf ist lb mal gee" "$U
fn main(): int64 {
    var m: lb := 1;
    var g: gee := 1;
    var f: N := (m as f64) * (g as f64);
    var ref: lbf := 1;
    PrintLn(FloatToStr((f as f64) - (ref as f64), 12));
    return 0;
}" '0.000000000000'

out "1 kip sind 1000 lbf" "$U
fn main(): int64 {
    var a: kip := 1;
    var b: lbf := a;
    PrintLn(FloatToStr(b as f64, 4));
    return 0;
}" '1000.0000'

out "1 BTU sind 1055,055853 J" "$U
fn main(): int64 {
    var a: BTU := 1;
    var b: J := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '1055.055853'

out "1 kcal sind 1000 cal" "$U
fn main(): int64 {
    var a: kcal := 1;
    var b: cal := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '1000.000'

out "1 kWh sind 3,6 MJ" "$U
fn main(): int64 {
    var a: kWh := 1;
    var b: MJ := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '3.600'

out "1 atm sind 1013,25 hPa" "$U
fn main(): int64 {
    var a: atm := 1;
    var b: hPa := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '1013.250'

out "1 bar sind 1000 mbar" "$U
fn main(): int64 {
    var a: bar := 1;
    var b: mbar := a;
    PrintLn(FloatToStr(b as f64, 3));
    return 0;
}" '1000.000'

out "1 atm sind 760 Torr" "$U
fn main(): int64 {
    var a: atm := 1;
    var b: Torr := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '760.000000'

out "1 inHg sind 25,4 mmHg" "$U
fn main(): int64 {
    var a: inHg := 1;
    var b: mmHg := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '25.400000'

# psi ist lbf je sqin — der Test rechnet den Quotienten und vergleicht.
out "1 psi ist lbf durch sqin" "$U
fn main(): int64 {
    var f: lbf := 1;
    var a: sqin := 1;
    var p: Pa := (f as f64) / (a as f64);
    var ref: psi := 1;
    PrintLn(FloatToStr(((p as f64) - (ref as f64)) / (ref as f64), 9));
    return 0;
}" '0.000000000'

out "1 bar sind 14,5037738 psi" "$U
fn main(): int64 {
    var a: bar := 1;
    var b: psi := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '14.503774'

echo "--- std.units: Rankine ist absolut, Fahrenheit nicht ---"

# Rankine darf ein Einheitentyp sein, weil sein Nullpunkt der absolute ist.
out "Siedepunkt: 373,15 K sind 671,67 Ra" "$U
fn main(): int64 {
    var k: K := 373.15;
    var r: Ra := k;
    PrintLn(FloatToStr(r as f64, 2));
    return 0;
}" '671.67'

# Gegenprobe zur AFFINEN Seite: der Siedepunkt in Fahrenheit ist 212, nicht
# 671,67. Wer Fahrenheit als Einheitentyp mit Faktor 5/9 fuehrt (so stand es
# bis #1953 da), bekommt genau die 671,67 — der Versatz fehlt. Die Funktion
# traegt ihn.
out "Fahrenheit braucht den Versatz" "$U
fn main(): int64 {
    PrintLn(FloatToStr(KelvinToFahrenheit(373.15), 2));
    return 0;
}" '212.00'

# Der Betrag wird gebildet, BEVOR verglichen wird: FloatToStr unterscheidet
# -0.0 von 0.0, und die Rundung kann je Rechenweg auf der anderen Seite der
# Null landen. Gemessen wird der Abstand, nicht sein Vorzeichen.
out "Fahrenheit-DIFFERENZ ist eine Rankine-Differenz" "$U
fn main(): int64 {
    var d: f64 := FahrenheitToCelsius(212.0) - FahrenheitToCelsius(32.0);
    var r: Ra := 180;
    var k: K := r;
    var ab: f64 := d - (k as f64);
    if (ab < 0.0) { ab := 0.0 - ab; }
    if (ab < 0.0000000001) { PrintLn(\"gleich\"); } else { PrintLn(FloatToStr(ab, 12)); }
    return 0;
}" 'gleich'

echo "--- std.units: Dimensionsgrenzen halten (Gegenprobe) ---"

rejects "ein Volumen ist keine Flaeche" "$U
fn main(): int64 {
    var v: galUS := 1;
    var a: sqft := v;
    return a as int64;
}" "Dimensionsgrenzen"

rejects "ein Druck ist keine Kraft" "$U
fn main(): int64 {
    var p: psi := 1;
    var f: lbf := p;
    return f as int64;
}" "Dimensionsgrenzen"

rejects "eine Masse ist keine Laenge" "$U
fn main(): int64 {
    var m: st := 1;
    var x: yd := m;
    return x as int64;
}" "Dimensionsgrenzen"

out "Kraft durch Flaeche IST ein Druck" "$U
fn main(): int64 {
    var f: N := 12;
    var a: m2 := 3;
    var p: Pa := f / a;
    PrintLn(FloatToStr(p as f64, 1));
    return 0;
}" '4.0'

echo "--- std.units: typografische Laengen ---"

out "1 inch sind 72 pt" "$U
fn main(): int64 {
    var a: inch := 1;
    var b: pt := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '72.000000'

out "1 pc sind 12 pt" "$U
fn main(): int64 {
    var a: pc := 1;
    var b: pt := a;
    PrintLn(FloatToStr(b as f64, 6));
    return 0;
}" '12.000000'

out "1 pt sind 20 twip" "$U
fn main(): int64 {
    var a: pt := 1;
    var b: twip := a;
    PrintLn(FloatToStr(b as f64, 5));
    return 0;
}" '20.00000'

# Der Faktor ist auf 14 Nachkommastellen gekuerzt. Statt das zu behaupten,
# wird der Fehler GEMESSEN: 1000 pt sind 0,352777... m, und die Abweichung
# muss unter einem Nanometer bleiben.
out "die Kuerzung auf 14 Stellen bleibt unter 1e-9" "$U
fn main(): int64 {
    var a: pt := 1000;
    var m1: m := a;
    var exakt: f64 := 1000.0 * 0.0254 / 72.0;
    var d: f64 := (m1 as f64) - exakt;
    if (d < 0.0) { d := 0.0 - d; }
    if (d < 0.000000001) { PrintLn(\"klein\"); } else { PrintLn(FloatToStr(d, 15)); }
    return 0;
}" 'klein'

echo "--- std.display: Pixel brauchen dpi ---"

out "300 px bei 300 dpi sind 25,4 mm" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPxZuMm(300.0, 300.0), 6));
    return 0;
}" '25.400000'

out "ein Zoll bei 96 dpi sind 96 px" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspInZuPx(1.0, 96.0), 3));
    return 0;
}" '96.000'

out "Hin und zurueck trifft wieder 210 mm" "$D
fn main(): int64 {
    var px: f64 := DspMmZuPx(210.0, 600.0);
    PrintLn(FloatToStr(DspPxZuMm(px, 600.0), 6));
    return 0;
}" '210.000000'

out "12 pt bei 144 dpi sind 24 px" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPtZuPx(12.0, 144.0), 3));
    return 0;
}" '24.000'

out "Pixel und Meter ueber dieselbe Auflaesung" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPxZuM(1200.0, 1200.0), 6));
    return 0;
}" '0.025400'

# DIE ANDERE SEITE: ungueltige Auflaesungen muessen NaN liefern. Eine
# Fassung, die hier 0 oder den Eingabewert zurueckgibt, bestuende alle
# Pruefungen darueber und waere trotzdem kaputt.
out "0 dpi ist kein Wert" "$D
fn main(): int64 {
    if (DspIstFehler(DspPxZuMm(300.0, 0.0))) { PrintLn(\"Fehler\"); } else { PrintLn(\"still\"); }
    return 0;
}" 'Fehler'

out "negative dpi sind kein Wert" "$D
fn main(): int64 {
    if (DspIstFehler(DspPxZuIn(300.0, 0.0 - 96.0))) { PrintLn(\"Fehler\"); } else { PrintLn(\"still\"); }
    return 0;
}" 'Fehler'

out "NaN als dpi faellt auf" "$D
fn main(): int64 {
    if (DspIstFehler(DspMmZuPx(210.0, DspFehler()))) { PrintLn(\"Fehler\"); } else { PrintLn(\"still\"); }
    return 0;
}" 'Fehler'

out "NaN als Laenge faellt auf" "$D
fn main(): int64 {
    if (DspIstFehler(DspMmZuPx(DspFehler(), 300.0))) { PrintLn(\"Fehler\"); } else { PrintLn(\"still\"); }
    return 0;
}" 'Fehler'

out "ein gueltiger Fall liefert KEINEN Fehler" "$D
fn main(): int64 {
    if (DspIstFehler(DspPxZuMm(300.0, 300.0))) { PrintLn(\"Fehler\"); } else { PrintLn(\"Wert\"); }
    return 0;
}" 'Wert'

echo "--- std.display: Punkt, Pica, Twip ohne dpi ---"

out "1 Zoll sind 72 pt" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspInZuPt(1.0), 3));
    return 0;
}" '72.000'

out "1 pt sind 0,352778 mm" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPtZuMm(1.0), 6));
    return 0;
}" '0.352778'

out "1 mm sind 2,834646 pt" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspMmZuPt(1.0), 6));
    return 0;
}" '2.834646'

out "1440 twip sind ein Zoll" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspTwipZuIn(1440.0), 6));
    return 0;
}" '1.000000'

out "1 pc sind 12 pt" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPcZuPt(1.0), 3));
    return 0;
}" '12.000'

# std.display rechnet den Faktor, std.units traegt ihn gekuerzt im Literal.
# Beide muessen dieselbe Laenge nennen — sonst hat das Repo zwei
# Wahrheiten ueber den Punkt (CLAUDE.md, "Die zweite Stelle").
out "std.display und std.units sagen dasselbe ueber pt" "$D
fn main(): int64 {
    var a: pt := 1000;
    var m1: m := a;
    var d: f64 := (m1 as f64) - DspPtZuM(1000.0);
    if (d < 0.0) { d := 0.0 - d; }
    if (d < 0.000000001) { PrintLn(\"gleich\"); } else { PrintLn(FloatToStr(d, 15)); }
    return 0;
}" 'gleich'

echo "--- std.display: CSS-Pixel und Geraetepixel ---"

# Ein CSS-Pixel ist 1/96 Zoll — eine Laenge. Das ist NICHT die
# Geraeteauflaesung; auf einem 227-dpi-Schirm liegt wer das verwechselt um
# den Faktor 2,37 daneben.
out "96 CSS-px sind ein Zoll" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspCssPxZuIn(96.0), 6));
    return 0;
}" '1.000000'

out "16 CSS-px sind 12 pt" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspCssPxZuPt(16.0), 3));
    return 0;
}" '12.000'

out "12 pt sind 16 CSS-px" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPtZuCssPx(12.0), 3));
    return 0;
}" '16.000'

out "ein CSS-px ist 0,264583 mm" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspCssPxZuMm(1.0), 6));
    return 0;
}" '0.264583'

out "devicePixelRatio 2 verdoppelt" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspCssPxZuGeraetePx(100.0, 2.0), 3));
    return 0;
}" '200.000'

out "und zurueck" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspGeraetePxZuCssPx(200.0, 2.0), 3));
    return 0;
}" '100.000'

out "192 dpi sind das Verhaeltnis 2" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspVerhaeltnisAusDpi(192.0), 3));
    return 0;
}" '2.000'

out "Verhaeltnis 0 ist kein Verhaeltnis" "$D
fn main(): int64 {
    if (DspIstFehler(DspCssPxZuGeraetePx(100.0, 0.0))) { PrintLn(\"Fehler\"); } else { PrintLn(\"still\"); }
    return 0;
}" 'Fehler'

echo "--- std.display: Auflaesung umrechnen und bestimmen ---"

out "72 dpi sind 28,346457 dpcm" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspDpiZuDpcm(72.0), 6));
    return 0;
}" '28.346457'

out "dpcm hin und zurueck" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspDpcmZuDpi(DspDpiZuDpcm(300.0)), 6));
    return 0;
}" '300.000000'

# 2835 ist genau die Zahl, die std/image/bmp.lyx als "72 DPI" in den Header
# schreibt. Die Umrechnung muss sie treffen, sonst gibt es im Repo zwei
# Auffassungen von 72 dpi.
out "72 dpi sind die 2835 px/m aus dem BMP-Header" "$D
fn main(): int64 {
    PrintInt(DspPxPerMGerundet(72.0));
    PrintLn(\"\");
    return 0;
}" '2835'

out "96 dpi sind 3780 px/m" "$D
fn main(): int64 {
    PrintInt(DspPxPerMGerundet(96.0));
    PrintLn(\"\");
    return 0;
}" '3780'

out "px/m hin und zurueck" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPxPerMZuDpi(DspDpiZuPxPerM(300.0)), 6));
    return 0;
}" '300.000000'

out "ungueltige dpi geben keinen Header-Wert" "$D
fn main(): int64 {
    PrintInt(DspPxPerMGerundet(0.0));
    PrintLn(\"\");
    return 0;
}" '-1'

out "Punktabstand bei 300 dpi sind 0,084667 mm" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPunktabstandMm(300.0), 6));
    return 0;
}" '0.084667'

out "Punktabstand hin und zurueck" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspDpiAusPunktabstandMm(DspPunktabstandMm(141.0)), 6));
    return 0;
}" '141.000000'

# X11 liefert DisplayWidth und DisplayWidthMM; daraus kommt die echte
# Auflaesung. 1920 px auf 508 mm sind die 96 dpi eines 20-Zoll-Schirms.
out "1920 px auf 508 mm sind 96 dpi" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspDpiAusPhysischMm(1920.0, 508.0), 3));
    return 0;
}" '96.000'

# MacBook Pro 13: 2560x1600 auf 13,3 Zoll — der Hersteller nennt 227 ppi.
out "2560x1600 auf 13,3 Zoll sind 227 ppi" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPpiAusDiagonale(2560.0, 1600.0, 13.3), 1));
    return 0;
}" '227.0'

out "Diagonale und ppi sind Umkehrungen" "$D
fn main(): int64 {
    var ppi: f64 := DspPpiAusDiagonale(1920.0, 1080.0, 24.0);
    PrintLn(FloatToStr(DspDiagonaleZoll(1920.0, 1080.0, ppi), 6));
    return 0;
}" '24.000000'

out "ohne Diagonale keine ppi" "$D
fn main(): int64 {
    if (DspIstFehler(DspPpiAusDiagonale(2560.0, 1600.0, 0.0))) { PrintLn(\"Fehler\"); } else { PrintLn(\"still\"); }
    return 0;
}" 'Fehler'

echo "--- std.display: ganzzahlige Bildgroessen ---"

# 210 mm bei 300 dpi sind 2480,3 px. ABGESCHNITTEN waeren es 2480 — ein
# Bild, das schmaler ist als das Papier. Aufgerundet werden muss es.
out "A4-Breite bei 300 dpi braucht 2481 px" "$D
fn main(): int64 {
    PrintInt(DspPxFuerMm(210.0, 300.0));
    PrintLn(\"\");
    return 0;
}" '2481'

out "A4-Hoehe bei 300 dpi braucht 3508 px" "$D
fn main(): int64 {
    PrintInt(DspPxFuerMm(297.0, 300.0));
    PrintLn(\"\");
    return 0;
}" '3508'

# Gegenprobe: wo es glatt aufgeht, darf NICHT um ein Pixel aufgerundet
# werden. Eine Fassung mit `floor(x)+1` waere von der Pruefung darueber
# erfuellt und hier rot.
out "ein glattes Mass wird nicht hochgerundet" "$D
fn main(): int64 {
    PrintInt(DspPxFuerIn(2.0, 300.0));
    PrintLn(\"\");
    return 0;
}" '600'

out "Layoutmasse werden gerundet, nicht aufgerundet" "$D
fn main(): int64 {
    PrintInt(DspPxGerundet(0.4));
    Print(\" \");
    PrintInt(DspPxGerundet(0.6));
    PrintLn(\"\");
    return 0;
}" '0 1'

out "ungueltige Eingabe gibt keine Bildgroesse" "$D
fn main(): int64 {
    PrintInt(DspPxFuerMm(210.0, 0.0));
    PrintLn(\"\");
    return 0;
}" '-1'

echo "--- std.display: Papiermasse im PDF-Nutzerraum ---"

# PDF rechnet in Punkten. 595x842 pt ist A4 — und das muss zu 210x297 mm
# passen, sonst steht im Repo eine Zahl, die nichts belegt.
out "595 pt sind 210 mm (auf einen halben Millimeter)" "$D
fn main(): int64 {
    var mm: f64 := DspPtZuMm(DspA4BreitePt());
    var d: f64 := mm - 210.0;
    if (d < 0.0) { d := 0.0 - d; }
    if (d < 0.5) { PrintLn(\"A4\"); } else { PrintLn(FloatToStr(mm, 3)); }
    return 0;
}" 'A4'

out "842 pt sind 297 mm (auf einen halben Millimeter)" "$D
fn main(): int64 {
    var mm: f64 := DspPtZuMm(DspA4HoehePt());
    var d: f64 := mm - 297.0;
    if (d < 0.0) { d := 0.0 - d; }
    if (d < 0.5) { PrintLn(\"A4\"); } else { PrintLn(FloatToStr(mm, 3)); }
    return 0;
}" 'A4'

out "Letter sind 8,5 auf 11 Zoll" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPtZuIn(DspLetterBreitePt()), 2));
    PrintLn(FloatToStr(DspPtZuIn(DspLetterHoehePt()), 2));
    return 0;
}" '8.50
11.00'

out "Legal ist 14 Zoll hoch" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspPtZuIn(DspLegalHoehePt()), 2));
    return 0;
}" '14.00'

out "A3-Breite ist die A4-Hoehe" "$D
fn main(): int64 {
    PrintLn(FloatToStr(DspA3BreitePt() - DspA4HoehePt(), 1));
    return 0;
}" '0.0'

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
