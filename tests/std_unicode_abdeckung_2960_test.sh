#!/usr/bin/env bash
# tests/std_unicode_abdeckung_2960_test.sh — #2960.
#
# Sechs der elf std-Units ohne jede Testreferenz gehoeren zur Unicode-Familie:
# std.unicode (17 exportierte Funktionen), std.unicode_case (9), std.grapheme
# (3) und die drei erzeugten Datentabellen std.unicode_data,
# std.unicode_gbdata, std.unicode_casedata (je eine Ladefunktion). Zusammen 32
# Funktionen, die nie gemessen wurden.
#
# Gemessen wird der WERT, nicht das Vorhandensein: Codepunkte als Zahl,
# Zeichenketten als Bytefolge, Laengen in Byte. Ein Test auf "uebersetzt" oder
# "Rueckgabe nicht leer" waere auch bei einer Identitaetsabbildung gruen -- und
# genau so eine stille Identitaet ist der Fehler, den man hier erwartet (die
# Tabellen werden erzeugt, eine leere Tabelle faellt sonst nicht auf).
#
# Die drei Datentabellen werden ueber ihre Wirkung geprueft, nicht ueber den
# Aufruf ihrer Ladefunktion: eine Abbildung, die nur aus der Tabelle kommen
# kann (Griechisch, Kyrillisch, Grapheme-Break-Daten), muss stimmen.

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
import std.text;
import std.unicode;
import std.unicode_case;
import std.grapheme;
import std.unicode_data;
import std.unicode_gbdata;
import std.unicode_casedata;

fn zeig(name: pchar, t: Text): void {
    Print(name); Print("=");
    PrintLn(TextToPchar(t) as pchar);
}
fn zahl(name: pchar, n: int64): void {
    Print(name); Print("="); PrintLn(IntToStr(n));
}

fn main(): int64 {
    // Die Ladefunktionen der erzeugten Tabellen. Sie sind der einzige
    // Export dieser drei Units; gemessen wird ihre WIRKUNG weiter unten.
    _ucdEnsure();
    _gbEnsure();
    _caseEnsure();

    // ---- std.unicode: Codepunkte ----
    zahl("tolower-A"c,       UnicodeToLower(65));
    zahl("toupper-a"c,       UnicodeToUpper(97));
    zahl("tolower-Auml"c,    UnicodeToLower(196));
    zahl("toupper-auml"c,    UnicodeToUpper(228));
    zahl("mal-unberuehrt"c,  UnicodeToLower(215));
    zahl("div-unberuehrt"c,  UnicodeToUpper(247));
    zahl("ws-space"c,        UnicodeIsWhitespace(32));
    zahl("ws-nbsp"c,         UnicodeIsWhitespace(160));
    zahl("ws-a"c,            UnicodeIsWhitespace(97));
    zahl("digit-5"c,         UnicodeIsAsciiDigit(53));
    zahl("digit-a"c,         UnicodeIsAsciiDigit(97));
    zahl("letter-a"c,        UnicodeIsAsciiLetter(97));
    zahl("letter-5"c,        UnicodeIsAsciiLetter(53));

    // ---- std.unicode: Text ----
    var t: Text := TextFromPchar("Straße Äpfel"c);
    zeig("upper"c, TextToUpper(t));
    zeig("lower"c, TextToLower(t));
    zeig("trim"c,      TextTrimUnicode(TextFromPchar("  xy  "c)));
    zeig("trimstart"c, TextTrimStartUnicode(TextFromPchar("  xy  "c)));

    // ---- std.unicode: Normalisierung (braucht std.unicode_data) ----
    // "a" + U+0301 (combining acute) -- die zusammengesetzte Form ist U+00E1.
    var g: Text := TextFromPchar("a\xCC\x81b"c);
    var nfc: Text := TextToNFC(g);
    zahl("nfc-bytes"c, TextByteLength(nfc));
    zahl("nfd-bytes"c, TextByteLength(TextToNFD(nfc)));
    zahl("norm-gleich"c, TextEqualsNormalized(g, nfc));
    zahl("roh-gleich"c,  TextEquals(g, nfc));
    zahl("norm-vergleich"c, TextCompareNormalized(g, nfc));
    zahl("norm-startswith"c, TextStartsWithNormalized(g, TextFromPchar("\xC3\xA1"c)));
    zahl("nfkc-bytes"c, TextByteLength(TextToNFKC(TextFromPchar("\xEF\xAC\x81"c))));
    zahl("nfkd-bytes"c, TextByteLength(TextToNFKD(TextFromPchar("\xEF\xAC\x81"c))));

    // ---- std.grapheme (braucht std.unicode_gbdata) ----
    zahl("graphemes"c,   TextGraphemeCount(g));
    zahl("gbyteoff1"c,   TextGraphemeByteOffset(g, 1));
    zeig("graphem0"c,    TextGraphemeAt(g, 0));
    zeig("graphem1"c,    TextGraphemeAt(g, 1));

    // ---- std.unicode_case (braucht std.unicode_casedata) ----
    // Diese Abbildungen kommen NUR aus der Tabelle: Griechisch und
    // Kyrillisch deckt die regelbasierte Fassung in std.unicode nicht ab.
    zahl("alpha-upper"c,   UnicodeToUpperFull(945));   // α -> Α
    zahl("alpha-regel"c,   UnicodeToUpper(945));       // ohne Tabelle: unveraendert
    zahl("be-upper"c,      UnicodeToUpperFull(1073));  // б -> Б
    zahl("omega-lower"c,   UnicodeToLowerFull(937));   // Ω -> ω
    zahl("cp-foldfull-A"c, UnicodeFoldFull(65));
    zeig("upperfull-gr"c,  TextToUpperFull(TextFromPchar("αβγ"c)));
    zeig("lowerfull-gr"c,  TextToLowerFull(TextFromPchar("ΑΒΓ"c)));
    zahl("fold-gleich"c,   TextEqualsFold(TextFromPchar("STRASSE"c), TextFromPchar("strasse"c)));
    zahl("fold-ungleich"c, TextEqualsFold(TextFromPchar("STRASSE"c), TextFromPchar("strassen"c)));
    zahl("fold-vgl"c,      TextCompareFold(TextFromPchar("abc"c), TextFromPchar("ABC"c)));
    zahl("containsfold"c,  TextContainsFold(TextFromPchar("Hallo Welt"c), TextFromPchar("WELT"c)));
    zahl("containsfold-nein"c, TextContainsFold(TextFromPchar("Hallo Welt"c), TextFromPchar("Mond"c)));
    // Die dokumentierte GRENZE: "simple" heisst 1:1, ss-Aufloesung gibt es
    // nicht (Kopf von std/unicode_case.lyx). Mitgemessen, damit die Grenze
    // nicht eines Tages still verschwindet oder still bleibt.
    zeig("upperfull-sz"c,  TextToUpperFull(TextFromPchar("straße"c)));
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

# ── std.unicode: Codepunkte, beide Richtungen und die Ausnahmen ───────────
pruef tolower-A      "97"  "std.unicode UnicodeToLower('A') = 97"
pruef toupper-a      "65"  "std.unicode UnicodeToUpper('a') = 65"
pruef tolower-Auml   "228" "std.unicode UnicodeToLower(U+00C4) = U+00E4 (Latin-1)"
pruef toupper-auml   "196" "std.unicode UnicodeToUpper(U+00E4) = U+00C4"
pruef mal-unberuehrt "215" "std.unicode U+00D7 (Multiplikationszeichen) bleibt unveraendert -- es liegt MITTEN im Buchstabenbereich"
pruef div-unberuehrt "247" "std.unicode U+00F7 (Divisionszeichen) bleibt unveraendert"
pruef ws-space       "1"   "std.unicode Leerzeichen gilt als Zwischenraum"
pruef ws-nbsp        "1"   "std.unicode U+00A0 gilt als Zwischenraum"
pruef ws-a           "0"   "std.unicode 'a' gilt NICHT als Zwischenraum -- die Gegenseite"
pruef digit-5        "1"   "std.unicode '5' ist eine ASCII-Ziffer"
pruef digit-a        "0"   "std.unicode 'a' ist keine ASCII-Ziffer"
pruef letter-a       "1"   "std.unicode 'a' ist ein ASCII-Buchstabe"
pruef letter-5       "0"   "std.unicode '5' ist kein ASCII-Buchstabe"

# ── std.unicode: Text ─────────────────────────────────────────────────────
pruef upper     "STRAßE ÄPFEL" "std.unicode TextToUpper hebt ASCII und Latin-1 (ß bleibt -- regelbasiert, 1:1)"
pruef lower     "straße äpfel" "std.unicode TextToLower senkt ASCII und Latin-1"
pruef trim      "xy"           "std.unicode TextTrimUnicode entfernt beidseitig"
pruef trimstart "xy  "         "std.unicode TextTrimStartUnicode entfernt NUR vorn -- die Gegenseite"

# ── Normalisierung: die Bytezahl, nicht die Wohlgeformtheit ───────────────
pruef nfc-bytes      "3" "std.unicode NFC fasst 'a'+U+0301 zu U+00E1 zusammen (2+1 Byte)"
pruef nfd-bytes      "4" "std.unicode NFD zerlegt U+00E1 wieder (1+2+1 Byte)"
pruef norm-gleich    "1" "std.unicode TextEqualsNormalized haelt zerlegt und zusammengesetzt fuer gleich"
pruef roh-gleich     "0" "dieselben Texte sind BYTEWEISE verschieden -- sonst wuerde die Zeile darueber nichts beweisen"
pruef norm-vergleich "0" "std.unicode TextCompareNormalized liefert 0 fuer normalisiert gleiche Texte"
pruef norm-startswith "1" "std.unicode TextStartsWithNormalized findet U+00E1 am Anfang von 'a'+U+0301"
pruef nfkc-bytes     "2" "std.unicode NFKC loest die Ligatur U+FB01 zu 'fi' auf (2 Byte)"
pruef nfkd-bytes     "2" "std.unicode NFKD ebenso"

# ── std.grapheme ──────────────────────────────────────────────────────────
pruef graphemes "2"  "std.grapheme zaehlt 'a'+U+0301+'b' als ZWEI Grapheme, nicht drei Codepunkte"
pruef gbyteoff1 "3"  "std.grapheme Byteversatz des zweiten Graphems ist 3"
# Erwartet wird die ZERLEGTE Folge 'a'+U+0301, nicht das vorkomponierte
# U+00E1: das Graphem soll gruppieren, nicht normalisieren. Als Literal im
# Testtext sehen beide gleich aus -- daher die Bytefolge ausdruecklich.
pruef graphem0  "$(printf 'a\xcc\x81')"  "std.grapheme erstes Graphem ist 'a'+U+0301 -- gruppiert, ohne zu normalisieren"
pruef graphem1  "b"  "std.grapheme zweites Graphem ist 'b'"

# ── std.unicode_case: die Tabelle muss wirklich gelesen werden ────────────
pruef alpha-upper "913"  "std.unicode_case U+03B1 (α) wird U+0391 (Α) -- das kann nur aus der Tabelle kommen"
pruef alpha-regel "945"  "std.unicode laesst U+03B1 unveraendert -- der Unterschied zwischen Regel und Tabelle, gemessen"
pruef be-upper    "1041" "std.unicode_case U+0431 (б) wird U+0411 (Б)"
pruef omega-lower "969"  "std.unicode_case U+03A9 (Ω) wird U+03C9 (ω)"
pruef cp-foldfull-A "97" "std.unicode_case UnicodeFoldFull('A') = 'a'"
pruef upperfull-gr "ΑΒΓ" "std.unicode_case TextToUpperFull hebt griechischen Text"
pruef lowerfull-gr "αβγ" "std.unicode_case TextToLowerFull senkt griechischen Text"
pruef fold-gleich   "1"  "std.unicode_case TextEqualsFold vergleicht ohne Gross/Klein"
pruef fold-ungleich "0"  "std.unicode_case TextEqualsFold trennt verschiedene Texte -- die Gegenseite"
pruef fold-vgl      "0"  "std.unicode_case TextCompareFold liefert 0 bei gleicher Folge"
pruef containsfold  "1"  "std.unicode_case TextContainsFold findet 'WELT' in 'Hallo Welt'"
pruef containsfold-nein "0" "std.unicode_case TextContainsFold findet 'Mond' NICHT"
# Die dokumentierte Grenze, ausdruecklich festgehalten: der Kopf von
# std/unicode_case.lyx sagt "simple = 1:1 Abbildungen, ss-Aufloesung und
# Sonderfaelle nicht abgedeckt". Der Name der Funktion (`...Full`) meint die
# vollstaendige TABELLE, nicht das vollstaendige Case-Mapping im Sinne von
# Unicode -- das ist eine Namensfalle und steht so in std/README.md.
pruef upperfull-sz "STRAßE" "std.unicode_case TextToUpperFull laesst ß stehen (simple 1:1, keine ss-Aufloesung) -- dokumentierte Grenze"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
