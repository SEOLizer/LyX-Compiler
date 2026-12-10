#!/usr/bin/env bash
# tests/std_buffer_vektor_abdeckung_2960_test.sh — #2960.
#
# Zwei der elf std-Units ohne jede Testreferenz: std.buffer (13 exportierte
# Funktionen) und std.vector_batch (13). Beide rechnen mit rohen Adressen --
# `peek64`/`poke64` auf ein Feld -- und genau dort traegt eine Grenze nichts
# (#2956). Gemessen wird deshalb der WERT jeder Rechnung und die WIRKUNG jeder
# Schreibfunktion im Speicher, nicht der Rueckgabewert allein.
#
# Jede Erwartung ist von Hand gegengerechnet und steht im Text der Pruefung:
# Normalisierung von (3,4) ist 3*1000000/5 = 600000, die gewichtete Summe von
# (3,4),(1,2),(10,0) mit 2,0,1 ist (16,8). Eine Erwartung, die aus dem Lauf
# selbst abgeschrieben waere, wuerde jeden Rechenfehler mit festschreiben.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.buffer;
import std.vector;
import std.vector_batch;

fn zahl(name: pchar, n: int64): void { Print(name); Print("="); PrintLn(IntToStr(n)); }

fn main(): int64 {
    zahl("cap-0-10"c, BufferCalculateCapacity(0, 10));
    zahl("cap-16-20"c, BufferCalculateCapacity(16, 20));
    zahl("cap-16-5"c, BufferCalculateCapacity(16, 5));
    var a: pchar := alloc(64) as pchar;
    var b: pchar := alloc(64) as pchar;
    BufferFill(a, 8, 65);
    BufferFill(b, 8, 65);
    if (BufferEquals(a, 8, b, 8)) { PrintLn("eq=1"); } else { PrintLn("eq=0"); }
    poke8(b as int64 + 3, 66);
    if (BufferEquals(a, 8, b, 8)) { PrintLn("eq2=1"); } else { PrintLn("eq2=0"); }
    if (BufferEquals(a, 8, b, 7)) { PrintLn("eqlen=1"); } else { PrintLn("eqlen=0"); }
    zahl("fill-byte"c, peek8(a as int64 + 7) & 255);
    zahl("find"c, BufferFind(b, 8, a, 1));
    poke8(b as int64, 88); poke8(b as int64+1, 89); poke8(b as int64+2, 90);
    zahl("find-xyz"c, BufferFind(b, 8, b, 3));
    var n: pchar := alloc(8) as pchar;
    poke8(n as int64, 90); poke8(n as int64+1, 81);
    zahl("find-nein"c, BufferFind(b, 8, n, 2));
    zahl("copy-rc"c, BufferCopy(a, b, 4));
    zahl("copy-wirkung"c, peek8(a as int64) & 255);
    var r: pchar := alloc(8) as pchar;
    poke8(r as int64, 1); poke8(r as int64+1, 2); poke8(r as int64+2, 3);
    BufferReverse(r, 3);
    zahl("rev0"c, peek8(r as int64) & 255);
    zahl("rev2"c, peek8(r as int64+2) & 255);
    var h: pchar := alloc(64) as pchar;
    zahl("bytehex-rc"c, ByteToHex(171, h));
    Print("bytehex="); PrintLn(h);
    var src: pchar := alloc(8) as pchar;
    poke8(src as int64, 0); poke8(src as int64+1, 255); poke8(src as int64+2, 16);
    zahl("tohex-rc"c, BufferToHex(src, 3, h));
    Print("tohex="); PrintLn(h);
    var back: pchar := alloc(16) as pchar;
    zahl("hexto-rc"c, HexToBuffer("00ff10"c, back));
    zahl("hexto-b1"c, peek8(back as int64 + 1) & 255);
    zahl("b64enc-3"c, Base64EncodedLen(3));
    zahl("b64enc-4"c, Base64EncodedLen(4));
    zahl("b64dec-4"c, Base64DecodedLen(4));
    var ap: pchar := alloc(32) as pchar;
    poke8(ap as int64, 65); poke8(ap as int64+1, 66);
    zahl("append-rc"c, BufferAppendString(ap, 2, "CD"c, 32));
    var outp: pchar := alloc(32) as pchar;
    zahl("tostr-rc"c, BufferToString(ap, 4, outp));
    Print("tostr="); PrintLn(outp);
    zahl("append-zuklein"c, BufferAppendString(ap, 2, "CD"c, 3));

    // vector_batch: drei Vec2 in einem Feld
    var arr: int64 := alloc(3 * 16);
    poke64(arr, 3); poke64(arr + 8, 4);
    poke64(arr + 16, 1); poke64(arr + 24, 2);
    poke64(arr + 32, 10); poke64(arr + 40, 0);
    var s: Vec2 := Vec2ArraySum(arr, 3);
    zahl("sum-x"c, s.x); zahl("sum-y"c, s.y);
    var av: Vec2 := Vec2ArrayAverage(arr, 3);
    zahl("avg-x"c, av.x); zahl("avg-y"c, av.y);
    var mx: Vec2 := Vec2ArrayMaxLength(arr, 3);
    zahl("max-x"c, mx.x);
    var mn: Vec2 := Vec2ArrayMinLength(arr, 3);
    zahl("min-x"c, mn.x);
    var leer: Vec2 := Vec2ArrayAverage(arr, 0);
    zahl("avg-leer-x"c, leer.x);
    var w: int64 := alloc(3 * 8);
    poke64(w, 2); poke64(w + 8, 0); poke64(w + 16, 1);
    var ws: Vec2 := Vec2ArrayWeightedSum(arr, w, 3);
    zahl("wsum-x"c, ws.x); zahl("wsum-y"c, ws.y);
    var t: Vec2 := Vec2New(100, 200);
    var sa: Vec2 := Vec2ArrayScaleAndAdd(t, arr, 2, 3);
    zahl("scaleadd-x"c, sa.x);
    var res: int64 := alloc(3 * 8);
    Vec2ArrayDotProducts(Vec2New(1, 1), arr, 3, res);
    zahl("dot0"c, peek64(res)); zahl("dot2"c, peek64(res + 16));
    Vec2ArrayDistancesSquared(Vec2New(0, 0), arr, 3, res);
    zahl("dist0"c, peek64(res));
    Vec2ArrayScale(arr, 3, 3);
    zahl("scale-x0"c, peek64(arr));
    Vec2ArrayTranslate(arr, Vec2New(1, 1), 3);
    zahl("transl-x0"c, peek64(arr));
    Vec2ArrayNegate(arr, 3);
    zahl("neg-x0"c, peek64(arr));
    var nrm: int64 := alloc(16);
    poke64(nrm, 3); poke64(nrm + 8, 4);
    Vec2ArrayNormalize(nrm, 1);
    zahl("norm-x"c, peek64(nrm)); zahl("norm-y"c, peek64(nrm + 8));
    return 0;
}
LYX

( cd "$ROOT" && "$LYXC" "$TMP/p.lyx" --std-path=. -o "$TMP/p" ) >"$TMP/build.log" 2>&1
if [ ! -x "$TMP/p" ]; then
  no "Testprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/build.log" | head -2 | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( ulimit -v 4000000; timeout 90 "$TMP/p" ) > "$TMP/p.out" 2>&1
RC=$?
if [ $RC -ne 0 ]; then
  no "Testprogramm endet mit rc=$RC: $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
h() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/p.out"; }
pruef() { if [ "$(h "$1")" = "$2" ]; then ok "$3"; else no "$3: '$(h "$1")', erwartet '$2'"; fi; }

# ── std.buffer: Kapazitaet ────────────────────────────────────────────────
pruef cap-0-10  "10" "std.buffer BufferCalculateCapacity(0,10) = 10 (aus dem Nichts genau der Bedarf)"
pruef cap-16-20 "32" "std.buffer verdoppelt 16 auf 32, wenn 20 gebraucht werden"
pruef cap-16-5  "16" "std.buffer laesst 16 stehen, wenn nur 5 gebraucht werden -- die Gegenseite"

# ── std.buffer: Vergleich, Suche, Schreiben ──────────────────────────────
pruef eq        "1"  "std.buffer BufferEquals haelt zwei gleiche Puffer fuer gleich"
pruef eq2       "0"  "std.buffer BufferEquals trennt bei EINEM abweichenden Byte in der Mitte"
pruef eqlen     "0"  "std.buffer BufferEquals trennt bei verschiedener Laenge"
pruef fill-byte "65" "std.buffer BufferFill schreibt das Byte bis zum LETZTEN Platz (Index 7 von 8)"
pruef find      "0"  "std.buffer BufferFind findet die Nadel am Anfang"
pruef find-nein "-1" "std.buffer BufferFind meldet -1, wenn die Nadel fehlt -- die Gegenseite"
pruef copy-rc      "4"  "std.buffer BufferCopy meldet die Zahl der kopierten Byte"
pruef copy-wirkung "88" "std.buffer BufferCopy hat wirklich geschrieben (Zielbyte ist jetzt das Quellbyte)"
pruef rev0 "3" "std.buffer BufferReverse dreht um: erstes Byte ist das alte letzte"
pruef rev2 "1" "std.buffer BufferReverse dreht um: letztes Byte ist das alte erste"

# ── std.buffer: Hex und Base64 ───────────────────────────────────────────
pruef bytehex-rc "2"      "std.buffer ByteToHex schreibt zwei Zeichen"
pruef bytehex   "AB"      "std.buffer ByteToHex(171) = 'AB' -- der WERT, nicht die Laenge"
pruef tohex-rc  "6"       "std.buffer BufferToHex meldet 2 Zeichen je Byte"
pruef tohex     "00FF10"  "std.buffer BufferToHex haelt die fuehrende Null (0x00) und die Reihenfolge"
pruef hexto-rc  "3"       "std.buffer HexToBuffer meldet die Zahl der Byte"
pruef hexto-b1  "255"     "std.buffer HexToBuffer liest 'ff' als 255 -- Rueckweg stimmt"
pruef b64enc-3  "4"       "std.buffer Base64EncodedLen(3) = 4"
pruef b64enc-4  "8"       "std.buffer Base64EncodedLen(4) = 8 (zweiter Block, aufgefuellt)"
pruef b64dec-4  "3"       "std.buffer Base64DecodedLen(4) = 3 -- Gegenstueck zur Zeile darueber"
pruef append-rc "4"       "std.buffer BufferAppendString meldet die neue Laenge"
pruef tostr     "ABCD"    "std.buffer BufferToString liefert den angehaengten Text"
pruef append-zuklein "-1" "std.buffer BufferAppendString meldet -1, wenn der Platz nicht reicht -- scheitert LAUT"

# ── std.vector_batch: jede Rechnung von Hand gegengerechnet ──────────────
# Feld: (3,4), (1,2), (10,0)
pruef sum-x "14" "std.vector_batch Summe x = 3+1+10 = 14"
pruef sum-y "6"  "std.vector_batch Summe y = 4+2+0 = 6"
pruef avg-x "4"  "std.vector_batch Mittel x = 14/3 = 4 (Ganzzahl)"
pruef avg-y "2"  "std.vector_batch Mittel y = 6/3 = 2"
pruef max-x "10" "std.vector_batch laengster Vektor ist (10,0): 100 > 25 > 5"
pruef min-x "1"  "std.vector_batch kuerzester Vektor ist (1,2): 5 < 25 < 100"
pruef avg-leer-x "0" "std.vector_batch Mittel ueber NULL Elemente ist der Nullvektor, keine Division durch Null"
pruef wsum-x "16" "std.vector_batch gewichtete Summe x = 2*3 + 0*1 + 1*10 = 16"
pruef wsum-y "8"  "std.vector_batch gewichtete Summe y = 2*4 + 0*2 + 1*0 = 8 -- das Gewicht 0 wirkt wirklich"
pruef scaleadd-x "128" "std.vector_batch ScaleAndAdd: 100 + 2*14 = 128"
pruef dot0 "7"  "std.vector_batch Skalarprodukt (3,4)·(1,1) = 7"
pruef dot2 "10" "std.vector_batch Skalarprodukt (10,0)·(1,1) = 10 -- jedes Element wird geschrieben, nicht nur das erste"
pruef dist0 "25" "std.vector_batch Abstandsquadrat (3,4) zum Ursprung = 25"
pruef scale-x0  "9"   "std.vector_batch Scale schreibt INS FELD: 3*3 = 9"
pruef transl-x0 "10"  "std.vector_batch Translate rechnet auf dem geschriebenen Wert weiter: 9+1 = 10"
pruef neg-x0    "-10" "std.vector_batch Negate dreht das Vorzeichen des Feldwerts"
pruef norm-x "600000" "std.vector_batch Normalize (3,4): 3*1000000/5 = 600000 (Festkomma, 1e6)"
pruef norm-y "800000" "std.vector_batch Normalize (3,4): 4*1000000/5 = 800000"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
