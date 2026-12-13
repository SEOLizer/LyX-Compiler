#!/usr/bin/env bash
# #2995/#2996/#3074/#3075/#3080: Full Case Folding, Puffergrenze beim Ersetzen,
# Zonenkuerzel, tote Dateien in der Wurzel.
#
#  #2995 UnicodeFoldFull und TextFoldFull trugen "Full" im Namen, leisteten aber
#        Simple Folding -- die Expansionsfaelle nach UAX #44 (CaseFolding.txt,
#        Status F) fehlten. "straße" und "STRASSE" verglichen damit UNGLEICH,
#        also genau das Paar, fuer das ein Aufrufer die Funktion nimmt.
#  #2996 StrReplace nimmt keine Puffergrenze und schreibt, bis die Eingabe
#        abgearbeitet ist -- in jeder uebrigen Unit mit Zielpuffer gibt es eine
#        Obergrenze. Neu: StrReplaceInto mit destMax und StrReplaceLaenge.
#  #3074 ml.lyx (1769 Zeilen) und simple.lyx lagen getrackt in der Wurzel, ohne
#        unit-Deklaration, an keinem Ziel, von keinem Test beruehrt -- eine
#        dritte Fassung der Rechnungen aus std/ml.lyx.
#  #3075 ZoneByCode kannte KEINE der zwoelf Sommerzeiten (gemeldet waren CEST
#        und NST) und Neufundland gar nicht.
#  #3080 Ein Kommentar in std/datetime.lyx nannte die mit #1820 behobene
#        DaysInMonth-Kollision noch als gegenwaertig.
#
# Gemessen wird die WIRKUNG, und bei jeder Aussage BEIDE Seiten: dass die
# richtigen Paare gleich vergleichen, waere auch von einer Fassung erfuellt, die
# alles gleich vergleicht -- deshalb stehen die trennenden Faelle daneben.
#
# Alle Laeufe stehen unter `ulimit -v`.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

echo "--- Zeit, Text, Repo-Hygiene (#2995/#2996/#3074/#3075/#3080) ---"

bau() {   # $1 Quelldatei -> $TMP/p ; gibt 1 bei Uebersetzungsfehler
  (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$TMP/p" >"$TMP/p.log" 2>&1)
}

# ── #2995: Full Case Folding ─────────────────────────────────────────────────
cat > "$TMP/fold.lyx" <<'EOF'
unit main;
import std.io;
import std.unicode;
import std.unicode_case;
fn z(name: pchar, a: pchar, b: pchar) {
  PrintStr(name); PrintStr("="c);
  PrintInt(TextEqualsFold(TextFromPchar(a), TextFromPchar(b)));
  PrintStr("\n"c);
}
fn main(): int64 {
  // Die Expansionsfaelle, die #2995 nennt
  z("sz_gross"c,  "straße"c, "STRASSE"c);
  z("sz_klein"c,  "straße"c, "strasse"c);
  z("sz_capital"c, "STRAẞE"c, "strasse"c);   // U+1E9E
  z("lig_fi"c,    "ﬁn"c,    "fin"c);
  z("lig_ff"c,    "ﬀ"c,     "ff"c);
  z("lig_ffi"c,   "ﬃ"c,    "ffi"c);          // drei Codepoints
  z("apos_n"c,    "ŉ"c,     "ʼn"c);          // U+0149
  // Was vorher schon ging -- darf nicht kaputtgehen
  z("ascii"c,     "STRASSE"c, "strasse"c);
  z("umlaut"c,    "MÄDCHEN"c, "mädchen"c);
  z("sigma"c,     "Σ"c,      "ς"c);
  // GEGENSEITE: verschiedene Texte muessen verschieden bleiben
  z("neg_laenger"c, "strasse"c,  "strassen"c);
  z("neg_anders"c,  "straße"c,   "strafe"c);
  z("neg_lig"c,     "ﬁn"c,      "fun"c);
  // Teilzeichenkette und Ordnung setzen auf derselben Faltung auf
  PrintStr("contains="c);
  PrintInt(TextContainsFold(TextFromPchar("Hauptstraße 5"c), TextFromPchar("STRASSE"c)));
  PrintStr("\n"c);
  PrintStr("compare_gleich="c);
  PrintInt(TextCompareFold(TextFromPchar("straße"c), TextFromPchar("strasse"c)));
  PrintStr("\n"c);
  // Die 1:1-Funktion bleibt, was sie ist (ASCII unveraendert)
  PrintStr("simple_A="c); PrintInt(UnicodeFoldFull(65)); PrintStr("\n"c);
  return 0;
}
EOF
if bau "$TMP/fold.lyx"; then
  (ulimit -v 4000000; "$TMP/p") > "$TMP/fold.out" 2>&1
  for f in sz_gross sz_klein sz_capital lig_fi lig_ff lig_ffi apos_n ascii umlaut sigma; do
    grep -q "^$f=1$" "$TMP/fold.out" \
      && ok "Fold: $f vergleicht gleich" \
      || nok "Fold: $f vergleicht gleich" "$(grep "^$f=" "$TMP/fold.out")"
  done
  for f in neg_laenger neg_anders neg_lig; do
    grep -q "^$f=0$" "$TMP/fold.out" \
      && ok "Fold-Gegenseite: $f bleibt verschieden" \
      || nok "Fold-Gegenseite: $f bleibt verschieden" "$(grep "^$f=" "$TMP/fold.out")"
  done
  grep -q "^contains=1$" "$TMP/fold.out" \
    && ok "TextContainsFold findet STRASSE in \"Hauptstraße 5\"" \
    || nok "TextContainsFold findet STRASSE in Hauptstraße" "$(grep '^contains=' "$TMP/fold.out")"
  grep -q "^compare_gleich=0$" "$TMP/fold.out" \
    && ok "TextCompareFold ordnet straße und strasse gleich" \
    || nok "TextCompareFold ordnet straße und strasse gleich" "$(grep '^compare_gleich=' "$TMP/fold.out")"
  grep -q "^simple_A=97$" "$TMP/fold.out" \
    && ok "UnicodeFoldFull bleibt die 1:1-Abbildung ('A' -> 'a')" \
    || nok "UnicodeFoldFull bleibt die 1:1-Abbildung" "$(grep '^simple_A=' "$TMP/fold.out")"
else
  nok "Fold-Programm uebersetzt" "$(tail -2 "$TMP/p.log")"
fi

# ── #2996: Puffergrenze beim Ersetzen ────────────────────────────────────────
cat > "$TMP/repl.lyx" <<'EOF'
unit main;
import std.io;
import std.alloc;
import std.string;
// Wachbytes hinter dem Nutzpuffer: 0xAA, damit ein Ueberschreiben auffaellt.
fn wach(blk: int64, ab: int64, bis: int64): int64 {
  var i: int64 := ab;
  while (i < bis) { if (peek8(blk + i) != 170) { return 1; } i += 1; }
  return 0;
}
fn fuell(blk: int64) {
  var i: int64 := 0;
  while (i < 256) { poke8(blk + i, 170); i += 1; }
}
fn main(): int64 {
  PrintStr("laenge="c); PrintInt(StrReplaceLaenge("aaaa"c, "a"c, "XXXX"c)); PrintStr("\n"c);
  PrintStr("laenge_ohne_treffer="c); PrintInt(StrReplaceLaenge("bbbb"c, "a"c, "XXXX"c)); PrintStr("\n"c);
  PrintStr("laenge_kuerzer="c); PrintInt(StrReplaceLaenge("aaaa"c, "aa"c, "b"c)); PrintStr("\n"c);

  // Zu kleiner Puffer: MUSS abweisen und darf nichts schreiben.
  var blk: int64 := alloc(256);
  fuell(blk);
  PrintStr("eng_rc="c); PrintInt(StrReplaceInto(blk as pchar, 16, "aaaa"c, "a"c, "XXXX"c));
  PrintStr("\n"c);
  PrintStr("eng_wach="c); PrintInt(wach(blk, 0, 48)); PrintStr("\n"c);

  // Genau passend (16 Zeichen + Nullbyte = 17).
  var b17: int64 := alloc(256);
  fuell(b17);
  PrintStr("pass_rc="c); PrintInt(StrReplaceInto(b17 as pchar, 17, "aaaa"c, "a"c, "XXXX"c));
  PrintStr("\n"c);
  PrintStr("pass_text="c); PrintStr(b17 as pchar); PrintStr("\n"c);
  PrintStr("pass_wach="c); PrintInt(wach(b17, 17, 48)); PrintStr("\n"c);

  // Eins zu klein -- die Grenze selbst pruefen, nicht nur weit daneben.
  var b16: int64 := alloc(256);
  fuell(b16);
  PrintStr("knapp_rc="c); PrintInt(StrReplaceInto(b16 as pchar, 16, "aaaa"c, "a"c, "XXXX"c));
  PrintStr("\n"c);
  PrintStr("knapp_wach="c); PrintInt(wach(b16, 0, 48)); PrintStr("\n"c);

  PrintStr("null_rc="c); PrintInt(StrReplaceInto(b16 as pchar, 0, "a"c, "a"c, "b"c)); PrintStr("\n"c);
  return 0;
}
EOF
if bau "$TMP/repl.lyx"; then
  (ulimit -v 4000000; "$TMP/p") > "$TMP/repl.out" 2>&1
  erw() { grep -q "^$1=$2$" "$TMP/repl.out" && ok "$3" || nok "$3" "$(grep "^$1=" "$TMP/repl.out")"; }
  erw laenge 16 "StrReplaceLaenge rechnet die Ausgabelaenge (4x 'a' -> 'XXXX' = 16)"
  erw laenge_ohne_treffer 4 "StrReplaceLaenge ohne Treffer ist die Eingabelaenge"
  erw laenge_kuerzer 2 "StrReplaceLaenge rechnet auch nach unten"
  erw eng_rc -1 "StrReplaceInto weist einen zu kleinen Puffer ab"
  erw eng_wach 0 "StrReplaceInto schreibt bei Ablehnung NICHTS (Wachbytes und Puffer unberuehrt)"
  erw pass_rc 16 "StrReplaceInto nimmt den genau passenden Puffer an"
  erw pass_text XXXXXXXXXXXXXXXX "StrReplaceInto schreibt das richtige Ergebnis"
  erw pass_wach 0 "StrReplaceInto bleibt im Puffer (Wachbytes dahinter unberuehrt)"
  erw knapp_rc -1 "StrReplaceInto weist einen um EINS zu kleinen Puffer ab (Nullbyte zaehlt mit)"
  erw knapp_wach 0 "StrReplaceInto schreibt auch dann nichts"
  erw null_rc -1 "StrReplaceInto weist destMax 0 ab"
else
  nok "Ersetzungsprogramm uebersetzt" "$(tail -2 "$TMP/p.log")"
fi

# ── #3075: Zonenkuerzel ──────────────────────────────────────────────────────
cat > "$TMP/zone.lyx" <<'EOF'
unit main;
import std.io;
import std.time;
fn z(code: pchar) {
  var t: TimeZone := ZoneByCode(code);
  PrintStr(code); PrintStr("="c); PrintInt(t.offset_seconds);
  PrintStr(":"c);
  if (ZoneCodeKnown(code)) { PrintStr("bekannt"c); } else { PrintStr("unbekannt"c); }
  PrintStr("\n"c);
}
fn main(): int64 {
  // Die zwoelf Sommerzeiten
  z("CEST"c); z("EEST"c); z("WEST"c); z("IDT"c); z("ACDT"c); z("AEDT"c);
  z("LHDT"c); z("CHADT"c); z("EASST"c); z("NZDT"c); z("AZOST"c); z("NFDT"c);
  // Neufundland
  z("NST"c); z("NDT"c);
  // Bestand -- darf sich nicht verschieben
  z("CET"c); z("GMT"c); z("UTC"c); z("IST"c); z("LINT"c); z("SST"c);
  // GEGENSEITE: erfundene Kuerzel bleiben unbekannt
  z("QQQ"c); z("XYZ"c); z("CESTX"c); z("CES"c);
  // Die Funktion und die Kette muessen UEBEREINSTIMMEN
  PrintStr("fn_cest="c); PrintInt(ZoneCEST().offset_seconds); PrintStr("\n"c);
  PrintStr("fn_nst="c);  PrintInt(ZoneNst().offset_seconds);  PrintStr("\n"c);
  PrintStr("fn_eest="c); PrintInt(ZoneEest().offset_seconds); PrintStr("\n"c);
  return 0;
}
EOF
if bau "$TMP/zone.lyx"; then
  (ulimit -v 4000000; "$TMP/p") > "$TMP/zone.out" 2>&1
  zerw() { grep -q "^$1=$2:$3$" "$TMP/zone.out" && ok "$4" || nok "$4" "$(grep "^$1=" "$TMP/zone.out")"; }
  zerw CEST   7200   bekannt "ZoneByCode(\"CEST\") = +7200"
  zerw EEST   10800  bekannt "ZoneByCode(\"EEST\") = +10800"
  zerw WEST   3600   bekannt "ZoneByCode(\"WEST\") = +3600"
  zerw IDT    10800  bekannt "ZoneByCode(\"IDT\") = +10800"
  zerw ACDT   37800  bekannt "ZoneByCode(\"ACDT\") = +37800"
  zerw AEDT   39600  bekannt "ZoneByCode(\"AEDT\") = +39600"
  zerw LHDT   39600  bekannt "ZoneByCode(\"LHDT\") = +39600"
  zerw CHADT  49500  bekannt "ZoneByCode(\"CHADT\") = +49500"
  zerw EASST  -18000 bekannt "ZoneByCode(\"EASST\") = -18000"
  zerw NZDT   46800  bekannt "ZoneByCode(\"NZDT\") = +46800"
  zerw NFDT   43200  bekannt "ZoneByCode(\"NFDT\") = +43200"
  zerw NST    -12600 bekannt "ZoneByCode(\"NST\") = -12600 (Neufundland, -03:30)"
  zerw NDT    -9000  bekannt "ZoneByCode(\"NDT\") = -9000"
  # AZOST traegt 0 und MUSS trotzdem als bekannt gelten -- der Fall, an dem sich
  # "unbekannt" und "Versatz null" auseinanderhalten lassen muessen.
  zerw AZOST  0      bekannt "ZoneByCode(\"AZOST\") = 0 und gilt als BEKANNT"
  zerw CET    3600   bekannt "Bestand: CET unveraendert"
  zerw GMT    0      bekannt "Bestand: GMT unveraendert (0 und bekannt)"
  zerw UTC    0      bekannt "Bestand: UTC unveraendert"
  zerw IST    19800  bekannt "Bestand: IST bleibt Indien (#1600)"
  zerw LINT   50400  bekannt "Bestand: LINT unveraendert"
  zerw SST    -39600 bekannt "Bestand: SST unveraendert"
  for c in QQQ XYZ CESTX CES; do
    zerw "$c" 0 unbekannt "Gegenseite: \"$c\" bleibt unbekannt"
  done
  # Kette und Einzelfunktion duerfen nicht auseinanderlaufen.
  for p in "fn_cest 7200" "fn_nst -12600" "fn_eest 10800"; do
    set -- $p
    grep -q "^$1=$2$" "$TMP/zone.out" \
      && ok "Funktion und Kette stimmen ueberein ($1 = $2)" \
      || nok "Funktion und Kette stimmen ueberein ($1)" "$(grep "^$1=" "$TMP/zone.out")"
  done
else
  nok "Zonenprogramm uebersetzt" "$(tail -2 "$TMP/p.log")"
fi

# ── #3074: keine losen .lyx in der Wurzel ────────────────────────────────────
lose="$(cd "$ROOT" && git ls-files '*.lyx' | awk -F/ 'NF==1' | tr '\n' ' ')"
if [ -z "${lose// /}" ]; then
  ok "keine getrackte .lyx-Datei im Wurzelverzeichnis"
else
  nok "keine getrackte .lyx-Datei im Wurzelverzeichnis" "$lose"
fi

# ── #3080: der Kommentar nennt den behobenen Zustand nicht mehr als gegenwaertig
# Geprueft wird die AUSSAGE, nicht die Abwesenheit der Nummer: der neue Text
# nennt #1262 weiterhin, aber als Rueckblick.
if grep -q "der Ausweg faellt also aus" "$ROOT/std/datetime.lyx"; then
  nok "std/datetime.lyx behauptet die #1262-Kollision nicht mehr als gegenwaertig" \
      "Satz 'der Ausweg faellt also aus' steht noch da"
else
  ok "std/datetime.lyx behauptet die #1262-Kollision nicht mehr als gegenwaertig"
fi
# Und die Lage selbst: beide Units zusammen importierbar.
cat > "$TMP/beide.lyx" <<'EOF'
unit main;
import std.io;
import std.time;
import std.datetime;
fn main(): int64 {
  PrintStr("tage="c); PrintInt(DaysInMonth(2026, 2)); PrintStr("\n"c);
  PrintStr("dt="c); PrintInt(DatetimeFromYmd(2026, 12, 13)); PrintStr("\n"c);
  return 0;
}
EOF
if bau "$TMP/beide.lyx"; then
  (ulimit -v 4000000; "$TMP/p") > "$TMP/beide.out" 2>&1
  grep -q "^tage=28$" "$TMP/beide.out" \
    && ok "std.time und std.datetime sind gemeinsam importierbar und DaysInMonth rechnet" \
    || nok "std.time und std.datetime gemeinsam importierbar" "$(head -2 "$TMP/beide.out")"
else
  nok "Doppelimport uebersetzt" "$(tail -2 "$TMP/p.log")"
fi

echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
