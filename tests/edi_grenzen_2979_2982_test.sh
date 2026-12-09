#!/usr/bin/env bash
# tests/edi_grenzen_2979_2982_test.sh — #2979, #2980, #2981, #2982.
#
# Vier Befunde aus dem Audit der Doku-Seite "guides:edi":
#
#   #2979 std.edi.core: EdiUnbWrite kopierte fest ACHT Zeichen aus
#         EDI_CTX_DATE, obwohl der Kommentar am Feld beide EDIFACT-Formen
#         erlaubt. Bei YYMMDD landeten das Nullbyte und ein Byte HINTER der
#         Zeichenkette im UNB-Segment -- kein gueltiges EDIFACT mehr, und es
#         trug fremde Bytes an den Geschaeftspartner.
#   #2980 std.edi.shipping: EdiSsccGenerate prueefte nichts, war `: void` und
#         erzeugte aus JEDER Fehleingabe eine SSCC mit korrekter Pruefziffer
#         -- kurze Eingabe aufgefuellt, lange abgeschnitten, Buchstabe zu 0.
#   #2981 std.edi.core: EdiDuplicateCheck gab bei belegtem Partnerplatz fuer
#         jede Referenz 0 ("neu") zurueck. Die Duplikatsperre war damit
#         lautlos aus; EdiSeqNext meldet dieselbe Grenze seit je mit -1.
#   #2982 std.edi.messages: EdiGenralRead alloziert den Body-Puffer fuer den
#         Aufrufer und nannte ihm nur die TEXTLAENGE -- das vom Guide
#         empfohlene free gab 20 statt 16384 Byte frei.
#
# Gemessen wird jeweils die Sache selbst, nicht eine Invariante: das ERZEUGNIS
# Byte fuer Byte (#2979), der RUECKGABEWERT und der unveraenderte Ausgabepuffer
# (#2980), die ANTWORT jenseits der Grenze (#2981), die PUFFERGROESSE (#2982).
# Ein Test auf "EdiSsccCheck(ergebnis) == 1" war fuer alle vier Fehleingaben
# gruen -- genau der blinde Invariantentest.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.edi.core;
import std.edi.shipping;
import std.edi.messages;

fn zeigeSeg(name: pchar, out: int64, n: int64): void {
    Print(name); Print("="); Print(IntToStr(n)); Print("|");
    var i: int64 := 0;
    while (i < n) {
        var c: int64 := peek8(out + i);
        if (c == 0) { Print("<NUL>"); } else { PrintChar(c); }
        i += 1;
    }
    PrintLn("");
}

fn schluessel(ziel: int64, nr: int64): void {
    poke8(ziel, 80);                  // 'P'
    var p: int64 := 1;
    var v: int64 := nr;
    if (v == 0) { poke8(ziel + p, 48); p += 1; }
    else {
        var z: int64 := alloc(8); var zn: int64 := 0;
        while (v > 0) { poke8(z + zn, 48 + (v % 10)); zn += 1; v := v / 10; }
        while (zn > 0) { zn -= 1; poke8(ziel + p, peek8(z + zn)); p += 1; }
        free(z, 8);
    }
    poke8(ziel + p, 0);
}

fn main(): int64 {
    // ── #2979 ────────────────────────────────────────────────────────────────
    var ctx: int64 := alloc(EDI_CTX_SIZE);
    EdiCtxInit(ctx);
    poke64(ctx + EDI_CTX_SENDER, "4098765000004"c as int64);
    poke64(ctx + EDI_CTX_SNDLEN, 13);
    poke64(ctx + EDI_CTX_RCVR,   "4012345000009"c as int64);
    poke64(ctx + EDI_CTX_RCVLEN, 13);
    poke64(ctx + EDI_CTX_ICREF,  "IC000042"c as int64);
    poke64(ctx + EDI_CTX_ICREFLEN, 8);
    poke64(ctx + EDI_CTX_TIME,   "0930"c as int64);
    var out: int64 := alloc(512);

    poke64(ctx + EDI_CTX_DATE, "20261209"c as int64);
    zeigeSeg("unb8"c, out, EdiUnbWrite(ctx, out, 512));
    poke64(ctx + EDI_CTX_DATE, "261209"c as int64);
    zeigeSeg("unb6"c, out, EdiUnbWrite(ctx, out, 512));
    // Gegenseite: eine Laenge, die EDIFACT nicht kennt, muss scheitern
    poke64(ctx + EDI_CTX_DATE, "2612"c as int64);
    Print("unb4rc="); PrintLn(IntToStr(EdiUnbWrite(ctx, out, 512)));
    poke64(ctx + EDI_CTX_DATE, "202612091"c as int64);
    Print("unb9rc="); PrintLn(IntToStr(EdiUnbWrite(ctx, out, 512)));
    // dieselbe Regel fuer die Zeit (HHMM/HHMMSS)
    poke64(ctx + EDI_CTX_DATE, "20261209"c as int64);
    poke64(ctx + EDI_CTX_TIME, "093015"c as int64);
    zeigeSeg("unbzeit6"c, out, EdiUnbWrite(ctx, out, 512));
    poke64(ctx + EDI_CTX_TIME, "09"c as int64);
    Print("unbzeit2rc="); PrintLn(IntToStr(EdiUnbWrite(ctx, out, 512)));

    // ── #2980 ────────────────────────────────────────────────────────────────
    // `out` wird vor jedem Aufruf mit '.' gefuellt: so ist sichtbar, ob eine
    // abgewiesene Eingabe trotzdem geschrieben hat.
    var sscc: int64 := alloc(32);
    var i: int64 := 0;
    i := 0; while (i < 31) { poke8(sscc + i, 46); i += 1; } poke8(sscc + 31, 0);
    Print("sscc17rc="); PrintLn(IntToStr(EdiSsccGenerate("34012345000000001"c, sscc)));
    Print("sscc17wert="); PrintLn(sscc as pchar);
    Print("sscc17check="); PrintLn(IntToStr(EdiSsccCheck(sscc as pchar, 18)));
    i := 0; while (i < 31) { poke8(sscc + i, 46); i += 1; } poke8(sscc + 31, 0);
    Print("sscc7rc="); PrintLn(IntToStr(EdiSsccGenerate("3401234"c, sscc)));
    Print("sscc7out="); PrintLn(sscc as pchar);
    i := 0; while (i < 31) { poke8(sscc + i, 46); i += 1; } poke8(sscc + 31, 0);
    Print("sscc19rc="); PrintLn(IntToStr(EdiSsccGenerate("3401234500000000199"c, sscc)));
    Print("sscc19out="); PrintLn(sscc as pchar);
    i := 0; while (i < 31) { poke8(sscc + i, 46); i += 1; } poke8(sscc + 31, 0);
    Print("ssccXrc="); PrintLn(IntToStr(EdiSsccGenerate("3401234500000000X"c, sscc)));
    Print("ssccXout="); PrintLn(sscc as pchar);

    // ── #2981 ────────────────────────────────────────────────────────────────
    var state: int64 := alloc(EDI_STATE_SIZE);
    EdiStateInit(state);
    Print("maxpartner="); PrintLn(IntToStr(EDI_MAX_PARTNERS));
    var schl: int64 := alloc(64);
    var k: int64 := 0;
    while (k < EDI_MAX_PARTNERS) {
        schluessel(schl, k);
        EdiDuplicateCheck(state, schl, "IC-A"c as int64);
        k += 1;
    }
    // Gegenseite: innerhalb der Grenze muss die Erkennung weiter arbeiten
    Print("p0wieder="); PrintLn(IntToStr(EdiDuplicateCheck(state, "P0"c as int64, "IC-A"c as int64)));
    Print("p0neu="); PrintLn(IntToStr(EdiDuplicateCheck(state, "P0"c as int64, "IC-NEU"c as int64)));
    // Jenseits der Grenze: nicht entscheidbar, zweimal dieselbe Antwort
    Print("pueber1="); PrintLn(IntToStr(EdiDuplicateCheck(state, "PUEBER"c as int64, "IC-A"c as int64)));
    Print("pueber2="); PrintLn(IntToStr(EdiDuplicateCheck(state, "PUEBER"c as int64, "IC-A"c as int64)));
    Print("pueberseq="); PrintLn(IntToStr(EdiSeqNext(state, "PUEBER"c as int64)));
    Print("statesize="); PrintLn(IntToStr(EDI_STATE_SIZE));

    // ── #2982 ────────────────────────────────────────────────────────────────
    var gout: int64 := alloc(512);
    var gw: int64 := EdiGenralWrite("Betreff"c as int64, "Freitext fuer GENRAL"c as int64, "REF-1"c as int64, gout, 512);
    var res: int64 := alloc(EDI_GENRAL_SIZE);
    Print("genralrc="); PrintLn(IntToStr(EdiGenralRead(gout, gw, res)));
    Print("genralbodylen="); PrintLn(IntToStr(peek64(res + EDI_GENRAL_BODYLEN)));
    Print("genralbodycap="); PrintLn(IntToStr(peek64(res + EDI_GENRAL_BODYCAP)));
    Print("genraltrunc="); PrintLn(IntToStr(EdiGenralTruncated(res)));
    Print("genralbody="); PrintLn(peek64(res + EDI_GENRAL_BODY) as pchar);
    EdiGenralFree(res);
    Print("genralnachfree="); PrintLn(IntToStr(peek64(res + EDI_GENRAL_BODY)));
    EdiGenralFree(res);          // zweiter Aufruf muss harmlos sein
    PrintLn("genralzweitesfree=ok");

    // Ein Freitext ueber der Startgroesse: 20000 Zeichen. Vorher war bei
    // 16384 still Schluss.
    var lang: int64 := alloc(20001);
    i := 0; while (i < 20000) { poke8(lang + i, 65 + (i % 26)); i += 1; }
    poke8(lang + 20000, 0);
    var lout: int64 := alloc(32768);
    var lw: int64 := EdiGenralWrite("Lang"c as int64, lang, 0, lout, 32768);
    Print("langgeschrieben="); PrintLn(IntToStr(lw));
    var lres: int64 := alloc(EDI_GENRAL_SIZE);
    EdiGenralRead(lout, lw, lres);
    Print("langbodylen="); PrintLn(IntToStr(peek64(lres + EDI_GENRAL_BODYLEN)));
    Print("langbodycap="); PrintLn(IntToStr(peek64(lres + EDI_GENRAL_BODYCAP)));
    Print("langtrunc="); PrintLn(IntToStr(EdiGenralTruncated(lres)));
    var lb: int64 := peek64(lres + EDI_GENRAL_BODY);
    Print("langb0="); PrintLn(IntToStr(peek8(lb)));
    Print("langb19999="); PrintLn(IntToStr(peek8(lb + 19999)));
    EdiGenralFree(lres);
    return 0;
}
EOF

( cd "$ROOT" && "$LYXC" "$TMP/p.lyx" --std-path=. -o "$TMP/p" ) >"$TMP/build.log" 2>&1
if [ ! -x "$TMP/p" ]; then
  no "Testprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/build.log" | head -2 | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( ulimit -v 4000000; timeout 60 "$TMP/p" ) > "$TMP/p.out" 2>&1
RC=$?
if [ $RC -ne 0 ]; then
  no "Testprogramm endet mit rc=$RC: $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
h() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/p.out"; }

# ── #2979 ───────────────────────────────────────────────────────────────────
UNB8="UNB+UNOA:1+4098765000004+4012345000009+20261209:0930+IC000042'"
UNB6="UNB+UNOA:1+4098765000004+4012345000009+261209:0930+IC000042'"
UNB66="UNB+UNOA:1+4098765000004+4012345000009+20261209:093015+IC000042'"
[ "$(h unb8)" = "62|$UNB8" ] && ok "#2979 UNB mit YYYYMMDD unveraendert (62 Byte)" \
  || no "#2979 UNB mit YYYYMMDD: '$(h unb8)', erwartet '62|$UNB8'"
[ "$(h unb6)" = "60|$UNB6" ] && ok "#2979 UNB mit YYMMDD ist gueltiges EDIFACT (60 Byte, kein NUL)" \
  || no "#2979 UNB mit YYMMDD: '$(h unb6)', erwartet '60|$UNB6' (alt: 62 Byte mit <NUL> und einem Fremdbyte)"
case "$(h unb6)" in
  *"<NUL>"*) no "#2979 UNB mit YYMMDD enthaelt weiter ein Nullbyte" ;;
  *) ok "#2979 UNB mit YYMMDD enthaelt kein Nullbyte" ;;
esac
[ "$(h unb4rc)" = "-1" ] && ok "#2979 vierstelliges Datum wird abgewiesen (-1)" \
  || no "#2979 vierstelliges Datum: rc=$(h unb4rc), erwartet -1"
[ "$(h unb9rc)" = "-1" ] && ok "#2979 neunstelliges Datum wird abgewiesen (-1)" \
  || no "#2979 neunstelliges Datum: rc=$(h unb9rc), erwartet -1"
[ "$(h unbzeit6)" = "64|$UNB66" ] && ok "#2979 HHMMSS wird in voller Laenge geschrieben" \
  || no "#2979 UNB mit HHMMSS: '$(h unbzeit6)', erwartet '64|$UNB66'"
[ "$(h unbzeit2rc)" = "-1" ] && ok "#2979 zweistellige Zeit wird abgewiesen (-1) -- dieselbe Regel wie beim Datum" \
  || no "#2979 zweistellige Zeit: rc=$(h unbzeit2rc), erwartet -1"

# ── #2980 ───────────────────────────────────────────────────────────────────
PUNKTE="..............................."
[ "$(h sscc17rc)" = "0" ] && ok "#2980 17 Ziffern ergeben EDI_OK" \
  || no "#2980 17 Ziffern: rc=$(h sscc17rc), erwartet 0"
[ "$(h sscc17wert)" = "340123450000000017" ] && ok "#2980 17 Ziffern ergeben die erwartete SSCC" \
  || no "#2980 17 Ziffern: '$(h sscc17wert)', erwartet 340123450000000017"
[ "$(h sscc17check)" = "1" ] && ok "#2980 erzeugte SSCC haelt der eigenen Pruefung stand -- die Gegenseite" \
  || no "#2980 EdiSsccCheck der erzeugten SSCC: $(h sscc17check), erwartet 1"
for f in "7:sscc7:7 Ziffern" "19:sscc19:19 Ziffern" "X:ssccX:Buchstabe an Stelle 17"; do
  key="${f#*:}"; key="${key%%:*}"; txt="${f##*:}"
  [ "$(h ${key}rc)" = "3" ] && ok "#2980 $txt wird abgewiesen (EDI_ERR_SYNTAX)" \
    || no "#2980 $txt: rc=$(h ${key}rc), erwartet 3 (EDI_ERR_SYNTAX)"
  [ "$(h ${key}out)" = "$PUNKTE" ] && ok "#2980 $txt laesst den Ausgabepuffer unberuehrt" \
    || no "#2980 $txt: out='$(h ${key}out)', erwartet unveraendert '$PUNKTE'"
done

# ── #2981 ───────────────────────────────────────────────────────────────────
[ "$(h maxpartner)" = "64" ] && ok "#2981 EDI_MAX_PARTNERS ist 64 (war 16)" \
  || no "#2981 EDI_MAX_PARTNERS=$(h maxpartner), erwartet 64"
[ "$(h statesize)" = "67080" ] && ok "#2981 EDI_STATE_SIZE passt zur Partnerzahl (8 + 64*1048)" \
  || no "#2981 EDI_STATE_SIZE=$(h statesize), erwartet 67080"
[ "$(h p0wieder)" = "1" ] && ok "#2981 innerhalb der Grenze wird das Duplikat erkannt (1)" \
  || no "#2981 Duplikat bei Partner 0: $(h p0wieder), erwartet 1"
[ "$(h p0neu)" = "0" ] && ok "#2981 innerhalb der Grenze gilt eine neue Referenz als neu (0) -- die Gegenseite" \
  || no "#2981 neue Referenz bei Partner 0: $(h p0neu), erwartet 0"
[ "$(h pueber1)" = "-1" ] && ok "#2981 jenseits der Partnergrenze: nicht entscheidbar (-1), nicht 'neu'" \
  || no "#2981 erster Aufruf jenseits der Grenze: $(h pueber1), erwartet -1 (alt: 0 = neu)"
[ "$(h pueber2)" = "-1" ] && ok "#2981 auch der zweite Aufruf derselben Referenz meldet -1" \
  || no "#2981 zweiter Aufruf jenseits der Grenze: $(h pueber2), erwartet -1 (alt: 0 -- dieselbe Referenz wieder 'neu')"
[ "$(h pueberseq)" = "-1" ] && ok "#2981 EdiSeqNext meldet dieselbe Grenze weiter mit -1" \
  || no "#2981 EdiSeqNext jenseits der Grenze: $(h pueberseq), erwartet -1"

# ── #2982 ───────────────────────────────────────────────────────────────────
[ "$(h genralrc)" = "0" ] && ok "#2982 EdiGenralRead liefert EDI_OK" \
  || no "#2982 EdiGenralRead: rc=$(h genralrc), erwartet 0"
[ "$(h genralbodylen)" = "20" ] && ok "#2982 BODYLEN ist die Textlaenge (20)" \
  || no "#2982 BODYLEN=$(h genralbodylen), erwartet 20"
[ "$(h genralbodycap)" = "16384" ] && ok "#2982 BODYCAP nennt die Puffergroesse (16384) -- vorher nicht erfragbar" \
  || no "#2982 BODYCAP=$(h genralbodycap), erwartet 16384"
[ "$(h genraltrunc)" = "0" ] && ok "#2982 kurzer Text ist nicht gekuerzt" \
  || no "#2982 TRUNC=$(h genraltrunc), erwartet 0"
[ "$(h genralbody)" = "Freitext fuer GENRAL" ] && ok "#2982 Body kommt unveraendert zurueck" \
  || no "#2982 Body='$(h genralbody)'"
[ "$(h genralnachfree)" = "0" ] && ok "#2982 EdiGenralFree setzt BODY auf 0" \
  || no "#2982 BODY nach EdiGenralFree: $(h genralnachfree), erwartet 0"
[ "$(h genralzweitesfree)" = "ok" ] && ok "#2982 zweites EdiGenralFree ist harmlos" \
  || no "#2982 zweites EdiGenralFree stuerzt ab"
[ "$(h langbodylen)" = "20000" ] && ok "#2982 20000-Zeichen-Text kommt VOLLSTAENDIG zurueck" \
  || no "#2982 langer Text: BODYLEN=$(h langbodylen), erwartet 20000 (alt: bei 16384 still Schluss)"
[ "$(h langbodycap)" -ge 20000 ] 2>/dev/null && ok "#2982 der Puffer ist mitgewachsen (BODYCAP $(h langbodycap))" \
  || no "#2982 BODYCAP=$(h langbodycap), erwartet >= 20000"
[ "$(h langtrunc)" = "0" ] && ok "#2982 langer Text ist nicht als gekuerzt gemeldet" \
  || no "#2982 TRUNC beim langen Text: $(h langtrunc), erwartet 0"
[ "$(h langb0)" = "65" ] && ok "#2982 erstes Byte des langen Texts stimmt" \
  || no "#2982 langer Text b0=$(h langb0), erwartet 65"
[ "$(h langb19999)" = "$(( 65 + 19999 % 26 ))" ] && ok "#2982 letztes Byte des langen Texts stimmt" \
  || no "#2982 langer Text b19999=$(h langb19999), erwartet $(( 65 + 19999 % 26 ))"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
