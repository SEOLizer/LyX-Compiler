#!/usr/bin/env bash
# tests/serialisierung_grenzen_2971_2973_test.sh — #2971, #2972, #2973.
#
# Drei Befunde aus dem Audit der Doku-Seite "guides:daten-serialisierung":
#
#   #2971 std.xml: XMLToArray ist als "flache Liste von Name/Text-Paaren"
#         dokumentiert, lieferte aber EINEN Eintrag -- Wurzelname plus alles
#         von '>' bis zum ERSTEN '</', also abgeschnittenes Markup als Text,
#         mit Erfolgsmeldung rc=1. Dazu eine stille Laengengrenze (1024,
#         unabhaengig von der Puffergroesse des Aufrufers), drei verschiedene
#         Obergrenzen auf derselben Bytefolge und eine fehlende Wurzel, die
#         als Erfolg gemeldet wurde.
#   #2972 std.yaml: Set auf einen NEUEN Schluessel unter einem VORHANDENEN
#         Knoten hing einen zweiten Block gleichen Namens an das Dokumentende,
#         und der Wert war danach ueber denselben Pfad nicht lesbar -- Get gab
#         still die Vorgabe zurueck. Dazu GetType auf einen Knoten: 0.
#   #2973 std.json: serializeArray uebersprang ein leeres Element der
#         Pipe-Zeichenkette samt Trennkomma -- stringify("a||b") gab
#         ["a","b"], die Elementzahl wich still von der Eingabe ab.
#
# Gemessen wird der WERT, nicht die Wohlgeformtheit: ein Test auf rc == 1
# (#2971), auf "Set kehrt zurueck" (#2972) oder auf isValidJSON der Ausgabe
# (#2973) war vor dem Fix in jedem Fall gruen.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# std.xml, std.yaml und std.json exportieren JE ein ParseString -- zusammen
# importiert ist der Name mehrdeutig (sema: "mehrdeutiges Symbol
# 'ParseString'"). Darum drei Programme statt einem.
cat > "$TMP/x.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.xml;

fn zeigeXml(titel: pchar, xml: pchar): void {
    var arr: int64 := alloc(4096);
    var rc: int64 := XMLToArray(xml, arr as pchar, 4096);
    Print(titel); Print("=rc:"); Print(IntToStr(rc));
    if (rc > 0) {
        var nb: int64 := alloc(512);
        var tb: int64 := alloc(2048);
        var e: int64 := arr;
        var i: int64 := 0;
        while (i < rc) {
            GetArrayEntryName(e as pchar, nb as pchar, 512);
            GetArrayEntryText(e as pchar, tb as pchar, 2048);
            Print("|"); Print(nb as pchar); Print(":"); Print(tb as pchar);
            e := e + XMLArrayEntrySize(e as pchar);
            i := i + 1;
        }
        free(nb, 512); free(tb, 2048);
    }
    PrintLn("");
    free(arr, 4096);
}

fn main(): int64 {
    zeigeXml("xkinder"c, "<config><name>server</name><port>8080</port></config>"c);
    zeigeXml("xleerraum"c, "<config>\n  <name>server</name>\n  <port>8080</port>\n</config>"c);
    zeigeXml("xblatt"c, "<name>server</name>"c);
    zeigeXml("xleer"c, "<config/>"c);
    zeigeXml("xselbst"c, "<config><a/><b>x</b></config>"c);
    zeigeXml("xattr"c, "<config version=\"1\"><name attr='x'>server</name></config>"c);
    zeigeXml("xrootattr"c, "<config version=\"1\"><name>server</name></config>"c);
    zeigeXml("xmix"c, "<config version=\"1\"><name attr='x'>server</name><port>8080</port></config>"c);
    zeigeXml("xohneattr"c, "<config><name>server</name><port>8080</port></config>"c);
    zeigeXml("xdekl"c, "<?xml version=\"1.0\"?><a><b>x</b></a>"c);
    zeigeXml("xzweiwurzeln"c, "<b>eins</b><c>zwei</c>"c);
    zeigeXml("xenkel"c, "<a><b><c>tief</c></b></a>"c);
    zeigeXml("xtextdaneben"c, "<a>text<b>x</b></a>"c);
    zeigeXml("xunbeendet"c, "<a><b>x</b>"c);
    zeigeXml("xfalschesende"c, "<a><b>x</c></a>"c);

    var klein: int64 := alloc(16);
    Print("xzuklein=rc:");
    PrintLn(IntToStr(XMLToArray("<config><name>server</name><port>8080</port></config>"c, klein as pchar, 10)));
    var arr1: int64 := alloc(256);
    XMLToArray("<name>server</name>"c, arr1 as pchar, 256);
    var kb: int64 := alloc(16);
    Print("xnamezuklein="); PrintLn(IntToStr(GetArrayEntryName(arr1 as pchar, kb as pchar, 2)));
    Print("xtextzuklein="); PrintLn(IntToStr(GetArrayEntryText(arr1 as pchar, kb as pchar, 3)));
    Print("xnamepasst="); PrintLn(IntToStr(GetArrayEntryName(arr1 as pchar, kb as pchar, 5)));
    var ce: int64 := alloc(64);
    Print("xcreate="); PrintLn(IntToStr(CreateArrayEntry("k"c, "wert"c, ce as pchar, 64)));
    Print("xcreatezuklein="); PrintLn(IntToStr(CreateArrayEntry("k"c, "wert"c, ce as pchar, 5)));
    return 0;
}
EOF

cat > "$TMP/y.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.yaml;

fn main(): int64 {
    var doc: int64 := ParseString("server:\n  host: localhost\n  port: 8080\nusers:\n  - a\n  - b\n"c);
    if (doc == 0) { PrintLn("ytypserver=PARSE-FEHLER"); return 1; }
    Print("ytypserver="); PrintLn(IntToStr(GetType(doc, "server"c)));
    Print("ytypport="); PrintLn(IntToStr(GetType(doc, "server.port"c)));
    Print("ytypusers="); PrintLn(IntToStr(GetType(doc, "users"c)));
    Print("ytypfehlt="); PrintLn(IntToStr(GetType(doc, "nixda"c)));
    SetInt(doc, "server.port"c, 9090);
    SetString(doc, "server.name"c, "prod"c);
    Print("ygetname="); PrintLn(GetString(doc, "server.name"c, "?"c));
    Print("ygetport="); PrintLn(IntToStr(GetInt(doc, "server.port"c, 0 - 1)));
    Print("ygethost="); PrintLn(GetString(doc, "server.host"c, "?"c));
    SetString(doc, "server.tls.cert"c, "/etc/c.pem"c);
    Print("ygettls="); PrintLn(GetString(doc, "server.tls.cert"c, "?"c));
    SetString(doc, "logging.level"c, "debug"c);
    Print("ygetlog="); PrintLn(GetString(doc, "logging.level"c, "?"c));
    // Das Dokument darf "server:" GENAU EINMAL am Zeilenanfang enthalten.
    var out: int64 := alloc(4096);
    var n: int64 := WriteString(doc, out as pchar, 4096);
    var s: pchar := out as pchar;
    var zaehler: int64 := 0;
    var i: int64 := 0;
    while (i < n) {
        if (StrCharAt(s, i) == 115 && (i == 0 || StrCharAt(s, i - 1) == 10)) {
            if (StrCharAt(s, i+1) == 101 && StrCharAt(s, i+2) == 114 && StrCharAt(s, i+3) == 118 &&
                StrCharAt(s, i+4) == 101 && StrCharAt(s, i+5) == 114 && StrCharAt(s, i+6) == 58) {
                zaehler := zaehler + 1;
            }
        }
        i := i + 1;
    }
    Print("yserverbloecke="); PrintLn(IntToStr(zaehler));
    return 0;
}
EOF

cat > "$TMP/j.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.json;

fn zeigeJson(titel: pchar, e: pchar): void {
    var d: int64 := alloc(2048);
    Print(titel); Print("=");
    PrintLn(stringify(d as pchar, e));
    free(d, 2048);
}

fn main(): int64 {
    zeigeJson("jleer"c, ""c);
    zeigeJson("jmitte"c, "a||b"c);
    zeigeJson("jeinfach"c, "a"c);
    zeigeJson("jzwei"c, "a|b"c);
    zeigeJson("jende"c, "a|"c);
    zeigeJson("janfang"c, "|a"c);
    zeigeJson("jdrei"c, "||"c);
    zeigeJson("jzahlen"c, "1|2"c);
    var d1: int64 := alloc(2048);
    var rcj: int64 := parseArray(d1 as pchar, "[\"a\",\"\",\"b\"]"c);
    Print("jparsearray="); PrintLn(IntToStr(rcj));
    var d2: int64 := alloc(2048);
    Print("jrundreise="); PrintLn(stringify(d2 as pchar, d1 as pchar));
    return 0;
}
EOF

: > "$TMP/p.out"
for teil in x y j; do
  ( cd "$ROOT" && "$LYXC" "$TMP/$teil.lyx" --std-path=. -o "$TMP/$teil" ) >"$TMP/build.$teil.log" 2>&1
  if [ ! -x "$TMP/$teil" ]; then
    no "Teilprogramm $teil uebersetzt nicht: $(grep -iE 'error' "$TMP/build.$teil.log" | head -2 | tr '\n' ' ')"
    echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
  fi
  ( ulimit -v 4000000; timeout 60 "$TMP/$teil" ) >> "$TMP/p.out" 2>&1
  RC=$?
  if [ $RC -ne 0 ]; then
    no "Teilprogramm $teil endet mit rc=$RC: $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
    echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
  fi
done

h() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/p.out"; }
pruef() {  # $1 Schluessel, $2 Soll, $3 Text, $4 (optional) alter Wert
  if [ "$(h "$1")" = "$2" ]; then ok "$3"
  else
    if [ -n "${4:-}" ]; then no "$3: '$(h "$1")', erwartet '$2' (alt: $4)"
    else no "$3: '$(h "$1")', erwartet '$2'"; fi
  fi
}

# ── #2971 ───────────────────────────────────────────────────────────────────
pruef xkinder      "rc:2|name:server|port:8080" "#2971 zwei Kindelemente ergeben ZWEI Eintraege mit ihrem Text" "rc:1 und 'config' / '<name>server'"
pruef xleerraum    "rc:2|name:server|port:8080" "#2971 Einrueckung und Zeilenumbrueche zwischen den Kindern stoeren nicht"
pruef xblatt       "rc:1|name:server"           "#2971 Blattwurzel ergibt einen Eintrag mit ihrem Text"
pruef xleer        "rc:1|config:"               "#2971 leeres Element ergibt einen Eintrag mit leerem Text"
pruef xselbst      "rc:2|a:|b:x"                "#2971 selbstschliessendes Kind zaehlt mit"
pruef xattr        "rc:3|@version:1|name:server|name/@attr:x" "#3440 Attribute werden Eintraege: Wurzel als @name, Kind als kind/@name (vorher rc:1|name:server)"
pruef xrootattr    "rc:2|@version:1|name:server" "#3440 Wurzelattribut wird als @version geliefert"
pruef xmix        "rc:4|@version:1|name:server|name/@attr:x|port:8080" "#3440 Attribute neben Kindern: Elementwerte unveraendert"
pruef xohneattr   "rc:2|name:server|port:8080" "#3440 Gegenprobe ohne Attribute: dieselben Elementwerte wie in xmix"
pruef xdekl        "rc:1|b:x"                   "#2971 XML-Deklaration wird uebersprungen"
pruef xzweiwurzeln "rc:0"                       "#2971 zwei Wurzeln werden abgewiesen" "rc:1 mit 'b'/'eins', '<c>' verschwand still"
pruef xenkel       "rc:0"                       "#2971 Enkelelemente werden abgewiesen statt als Markup geliefert" "rc:1 mit '<c>tief' als Text"
pruef xtextdaneben "rc:0"                       "#2971 Text neben Kindelementen wird abgewiesen"
pruef xunbeendet   "rc:0"                       "#2971 nicht geschlossene Wurzel wird abgewiesen"
pruef xfalschesende "rc:0"                      "#2971 nicht passendes Schlusstag wird abgewiesen"
pruef xzuklein     "rc:-1"                      "#2971 zu kleiner Ausgabepuffer meldet -1" "stille Kuerzung bei 1024"
pruef xnamezuklein "-1"                         "#2971 GetArrayEntryName meldet -1, wenn der Puffer nicht reicht" "kopierte 64 und gab die VOLLE Laenge zurueck"
pruef xtextzuklein "-1"                         "#2971 GetArrayEntryText meldet -1, wenn der Puffer nicht reicht"
pruef xnamepasst   "4"                          "#2971 passender Puffer liefert die Namenslaenge -- die Gegenseite"
pruef xcreate      "9"                          "#2971 CreateArrayEntry schreibt 2+1+2+4 Byte"
pruef xcreatezuklein "-1"                       "#2971 CreateArrayEntry meldet -1, wenn der Puffer nicht reicht" "schnitt bei 64/256 still ab"

# ── #2972 ───────────────────────────────────────────────────────────────────
pruef ytypserver  "6" "#2972 GetType auf einen Knoten liefert YAML_MAP (6)" "0 = YAML_NULL"
pruef ytypusers   "5" "#2972 GetType auf eine Folge liefert YAML_SEQ (5)"   "0 = YAML_NULL"
pruef ytypport    "2" "#2972 GetType auf einen Skalar liefert weiter YAML_INT (2) -- die Gegenseite"
pruef ytypfehlt   "0" "#2972 GetType auf einen fehlenden Pfad liefert YAML_NULL (0)"
pruef ygetname    "prod" "#2972 neuer Schluessel unter vorhandenem Knoten ist danach LESBAR" "'?' -- die Vorgabe, still"
pruef ygetport    "9090" "#2972 vorhandener Schluessel wird weiter geaendert"
pruef ygethost    "localhost" "#2972 der Nachbarschluessel bleibt unberuehrt"
pruef ygettls     "/etc/c.pem" "#2972 neuer ZWISCHENknoten unter vorhandenem Knoten ist lesbar"
pruef ygetlog     "debug" "#2972 ein ganz neuer Oberknoten wird weiter am Ende angelegt"
pruef yserverbloecke "1" "#2972 das Dokument enthaelt 'server:' genau EINMAL" "2 -- zwei gleichnamige Schluessel auf derselben Ebene"

# ── #2973 ───────────────────────────────────────────────────────────────────
pruef jmitte   '["a","","b"]' "#2973 leeres Element wird als \"\" geschrieben" '["a","b"]'
pruef jleer    '[]'           "#2973 leere Eingabe bleibt [] -- nicht [\"\"]"
pruef jeinfach '["a"]'        "#2973 ein Element unveraendert"
pruef jzwei    '["a","b"]'    "#2973 zwei Elemente unveraendert"
pruef jende    '["a",""]'     "#2973 abschliessendes Trennzeichen ergibt ein leeres Element"
pruef janfang  '["","a"]'     "#2973 fuehrendes Trennzeichen ergibt ein leeres Element"
pruef jdrei    '["","",""]'   "#2973 zwei Trennzeichen ergeben drei leere Elemente"
pruef jzahlen  '[1,2]'        "#2973 Zahlen bleiben unquotiert"
pruef jparsearray "0"         "#2973 parseArray liest [\"a\",\"\",\"b\"] fehlerfrei"
pruef jrundreise '["a","","b"]' "#2973 Rundreise parseArray -> stringify ist verlustfrei"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
