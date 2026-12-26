#!/usr/bin/env bash
# tests/ebnf_schluesselwoerter_2950_2952_test.sh — #2950, #2951, #2952.
#
# Drei Befunde des Syntax-Audits (work/syntax-audit.md S-1, S-2, S-3, S-5, S-6):
#
#   #2950 Die Top-Level-Aufzaehlung in docs/ebnf.md kannte die form-Deklaration
#         nicht, obwohl sie uebersetzt; "form" kam in keiner Produktion vor.
#         Die Grammatik, die es gibt (docs/lfd-ebnf.md), beschreibt den ANDEREN der
#         beiden LFD-Leser, und "signal" steht in keinem von beiden.
#   #2951 Zwei Listen weicher Schluesselwoerter in derselben Datei (6 vs. 20),
#         die mit der Ueberschrift war die unvollstaendige, und die Begruendung
#         "der Lexer kennt sie" trifft fuer 19 von 20 nicht zu. Zehn der zwanzig
#         Woerter kommen im Quellbaum gar nicht vor.
#   #2952 pool { } uebersetzte ohne Produktion in docs/ebnf.md; `where` war
#         reserviert und halb gebaut (Parser+sema, kein Codegen) und in sieben
#         gemessenen Positionen unerreichbar.
#
# Gemessen werden BEIDE Seiten: dass die reservierten Woerter abgewiesen
# werden UND dass die weichen Woerter als Bezeichner durchgehen und an ihrer
# Syntaxstelle wirken. Eine Liste, die nur die eine Richtung prueft, waere auch
# von einer viel zu weiten Reservierung erfuellt.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Die 69 reservierten Woerter aus docs/ebnf.md 2.1.
# T1: `between` (#2810) und `overlaps` (#2812) kamen dazu.
RESERVIERT="abstract and array as assert between overlaps break case catch class co con continue
default dim dispose do downto else enum extends extern false finally fn for if
implements import in interface is let Map match new not null or override panic
parallel pool private protected pub public repeat return RingBuffer self Set
signal static struct super switch throw to true try type unit until utype var
virtual while"
# Weiche Woerter aus docs/ebnf.md 2.2 plus die Sonderfaelle char/where/value und die
# zehn Woerter, die die alte Liste faelschlich fuehrte.
# `step` steht seit #2832 in dieser Gruppe: es ist an EINER Stelle Syntax
# (hinter der oberen Grenze einer Zaehlschleife) und bleibt ueberall sonst
# Bezeichner -- im Baum ist es das rund ein Dutzend Mal.
WEICH="asm defer limit range wraps form widget layout char where value end exit
from key loop next of start step then"

# Das Erzeugnis VOR jedem Lauf wegraeumen: sonst entscheidet eine Datei aus
# dem vorigen Durchgang, und jeder Fehlschlag sieht wie ein Erfolg aus.
uebersetzt() {  # $1 Quelltext → 0 wenn uebersetzt
  rm -f "$TMP/t"
  printf '%s\n' "$1" > "$TMP/t.lyx"
  ( cd "$ROOT" && "$LYXC" "$TMP/t.lyx" --std-path=. -o "$TMP/t" ) >"$TMP/t.log" 2>&1
  [ -x "$TMP/t" ] && return 0
  return 1
}
laeuft() {  # $1 Quelltext → Ausgabe auf stdout
  rm -f "$TMP/r"
  printf '%s\n' "$1" > "$TMP/r.lyx"
  ( cd "$ROOT" && "$LYXC" "$TMP/r.lyx" --std-path=. -o "$TMP/r" ) >"$TMP/r.log" 2>&1
  [ -x "$TMP/r" ] || { echo "UEBERSETZT-NICHT: $(grep -iE 'error' "$TMP/r.log" | head -1)"; return; }
  ( ulimit -v 4000000; timeout 30 "$TMP/r" ) 2>&1
}

# ── Seite 1: die reservierten Woerter werden abgewiesen ─────────────────────
rfehler=0; rzahl=0
for w in $RESERVIERT; do
  rzahl=$((rzahl+1))
  if uebersetzt "unit main;
fn f($w: int64): int64 { return $w; }
fn main(): int64 { return f(1); }"; then
    echo "   '$w' ist als Parametername zulaessig, steht aber in 2.1"
    rfehler=$((rfehler+1))
  fi
done
if [ "$rzahl" -eq 69 ]; then ok "#2951 docs/ebnf.md 2.1 fuehrt 67 Woerter (die Zahl in der Einleitung stimmt)"
else no "#2951 die Liste in diesem Test hat $rzahl Woerter, 2.1 nennt 69"; fi
if [ "$rfehler" -eq 0 ]; then ok "#2951 alle 67 Woerter aus 2.1 werden als Parametername abgewiesen"
else no "#2951 $rfehler Wort/Woerter aus 2.1 sind doch Bezeichner"; fi

# Gegenprobe: 2.1 nennt genau die Woerter der Lexertabelle plus self.
DOC="$(awk '/^## 2.1 Reserved Keywords/,/^Zwei Sonderfaelle/' "$ROOT/docs/ebnf.md" \
       | sed -n '/^```text/,/^```/p' | grep -v '^```' | tr ' ' '\n' | grep -v '^$' | sort)"
DOCZAHL="$(printf '%s\n' "$DOC" | wc -l)"
if [ "$DOCZAHL" -eq 69 ]; then ok "#2951 der Textblock in 2.1 enthaelt 69 Woerter"
else no "#2951 der Textblock in 2.1 enthaelt $DOCZAHL Woerter, die Einleitung nennt 69"; fi
if [ "$(printf '%s\n' "$DOC" | tr '\n' ' ')" = "$(printf '%s\n' $RESERVIERT | sort | tr '\n' ' ')" ]; then
  ok "#2951 der Textblock in 2.1 und die gemessene Liste sind wortgleich"
else
  no "#2951 Textblock und Messung weichen ab: $(printf '%s\n' "$DOC" | tr '\n' ' ')"
fi
if grep -qE '(^| )where( |$)' <<< "$(printf '%s\n' "$DOC" | tr '\n' ' ')"; then
  no "#2952 'where' steht noch in 2.1"
else ok "#2952 'where' steht nicht mehr in 2.1"; fi

# ── Seite 2: die weichen Woerter sind Bezeichner ───────────────────────────
wfehler=0
for w in $WEICH; do
  if ! uebersetzt "unit main;
fn f($w: int64): int64 { return $w; }
fn main(): int64 { return f(1); }"; then
    echo "   '$w' wird als Parametername abgewiesen: $(grep -iE 'error' "$TMP/t.log" | head -1)"
    wfehler=$((wfehler+1))
  fi
done
if [ "$wfehler" -eq 0 ]; then ok "#2951 alle 21 weichen bzw. freien Woerter sind als Parametername zulaessig"
else no "#2951 $wfehler weiche Woerter sind doch reserviert"; fi

# Alle vier zusammen in einer Signatur — die Messung aus dem Issue.
A="$(laeuft 'unit main;
import std.io;
fn f(defer: int64, range: int64, limit: int64, char: int64): int64 {
    return defer + range + limit + char;
}
fn main(): int64 { PrintLn(f(1, 2, 3, 4)); return 0; }')"
[ "$A" = "10" ] && ok "#2951 defer/range/limit/char zusammen als Parameter liefern 10" \
                || no "#2951 defer/range/limit/char als Parameter: '$A', erwartet 10"

# ── Seite 3: jedes weiche Wort WIRKT an seiner Stelle ──────────────────────
# defer: der Weg wird gemessen, nicht das Ergebnis -- die Reihenfolge.
A="$(laeuft 'unit main;
import std.io;
fn main(): int64 {
    var defer: int64 := 100;
    defer { PrintLn(defer); }
    PrintLn(7);
    return 0;
}')"
[ "$(echo "$A" | tr "\n" " ")" = "7 100 " ] \
  && ok "#2951 'defer' wirkt auch dann als DeferStmt, wenn eine Variable 'defer' heisst (Reihenfolge 7 100)" \
  || no "#2951 defer-Kollision: '$(echo "$A" | tr "\n" " ")', erwartet '7 100 '"

# limit: zaehlt die Durchlaeufe, nicht nur "uebersetzt".
# Beide Seiten: ueber der Schranke bricht der Lauf mit eigener Meldung ab,
# unter der Schranke laeuft die Schleife bis zum Ende durch.
A="$(laeuft 'unit main;
import std.io;
fn main(): int64 {
    var i: int64 := 0;
    var n: int64 := 0;
    while (i < 1000) limit(3) { n := n + 1; i := i + 1; }
    PrintLn(n);
    return 0;
}')"
[ "$A" = "Schleifenschranke ueberschritten: limit(3)" ] \
  && ok "#2951 'limit(3)' bricht den Lauf beim vierten Durchlauf mit eigener Meldung ab" \
  || no "#2951 limit(3) ueber der Schranke: '$A'"
A="$(laeuft 'unit main;
import std.io;
fn main(): int64 {
    var i: int64 := 0;
    var n: int64 := 0;
    while (i < 3) limit(10) { n := n + 1; i := i + 1; }
    PrintLn(n);
    return 0;
}')"
[ "$A" = "3" ] && ok "#2951 'limit(10)' laesst drei Durchlaeufe durch -- die Gegenseite" \
               || no "#2951 limit(10) unter der Schranke: '$A', erwartet 3"
A="$(laeuft 'unit main;
import std.io;
fn main(): int64 {
    var limit: int64 := 42;
    PrintLn(limit);
    return 0;
}')"
[ "$A" = "42" ] && ok "#2951 'limit' ausserhalb der while-Stelle bleibt ein Bezeichner" \
                || no "#2951 limit als Variable: '$A', erwartet 42"

# range: erzeugt Code (vor #1007 nicht).
A="$(laeuft 'unit main;
import std.io;
fn main(): int64 {
    var n: int64 := 0;
    for i in range(4) { n := n + 1; }
    PrintLn(n);
    return 0;
}')"
[ "$A" = "4" ] && ok "#2951 'range(4)' laeuft vier Durchlaeufe" || no "#2951 range(4): '$A', erwartet 4"

# asm: wirkt nur vor '{'.
uebersetzt 'unit main;
fn main(): int64 {
    var asm: int64 := 5;
    return asm - 5;
}' && ok "#2951 'asm' ohne folgendes '{' bleibt ein Bezeichner" \
   || no "#2951 'asm' als Variable abgewiesen"

# wraps/range an utype — die zweite Stelle derselben Woerter.
uebersetzt 'unit main;
utype M: Laenge = 1 range 0..100;
fn main(): int64 { return 0; }' && ok "#2951 'range' wirkt auch in utype (LO..HI)" \
   || no "#2951 utype ... range 0..100 abgewiesen"
uebersetzt 'unit main;
utype W: Winkel = 1 wraps 0..360;
fn main(): int64 { return 0; }' && ok "#2951 'wraps' wirkt in utype (LO..HI)" \
   || no "#2951 utype ... wraps 0..360 abgewiesen"

# ── #2950: form ─────────────────────────────────────────────────────────────
A="$(laeuft 'unit main;
import std.io;
form Haupt "Titel" {
  layout V {
    widget Button btnOk {
      text: "OK";
      signal OnClick: handler;
    }
  }
}
fn main(): int64 { PrintLn(1); return 0; }')"
[ "$A" = "1" ] && ok "#2950 eine form-Deklaration am Programmanfang uebersetzt und laeuft" \
               || no "#2950 form-Programm: '$A', erwartet 1"
uebersetzt 'unit main;
import std.io;
fn main(): int64 { var form: int64 := 3; PrintLn(form); return 0; }' \
  && ok "#2950 'form' ausserhalb der Top-Level-Stelle bleibt ein Bezeichner" \
  || no "#2950 'form' als Variable abgewiesen"
grep -q '^LfdFormDecl  *=' "$ROOT/docs/ebnf.md" \
  && ok "#2950 docs/ebnf.md definiert LfdFormDecl" || no "#2950 docs/ebnf.md hat keine LfdFormDecl-Produktion"
grep -q 'LfdFormDecl' <<< "$(awk '/^TopDecl  *=/,/;$/' "$ROOT/docs/ebnf.md")" \
  && ok "#2950 die TopDecl-Aufzaehlung nennt LfdFormDecl" \
  || no "#2950 LfdFormDecl haengt in keiner Aufzaehlung -- definiert, aber nicht erreichbar"
grep -q 'lfd-ebnf.md' "$ROOT/docs/ebnf.md" \
  && ok "#2950 docs/ebnf.md nennt docs/lfd-ebnf.md als Begleitgrammatik" || no "#2950 docs/ebnf.md nennt docs/lfd-ebnf.md nicht"
grep -q 'src/parser.lyx' "$ROOT/docs/lfd-ebnf.md" \
  && ok "#2950 docs/lfd-ebnf.md nennt, fuer welchen der zwei Leser sie gilt" \
  || no "#2950 docs/lfd-ebnf.md benennt den zweiten Leser nicht"
# Die Abweichung selbst: 'signal' steht im Quellparser und in keinem der beiden
# anderen Orte. Faellt diese Messung, ist die Abweichung aufgeloest und der
# Hinweis in docs/lfd-ebnf.md muss weg -- der Test wird dann absichtlich rot.
S_SRC="$(grep -c 'TK_SIGNAL' "$ROOT/src/parser.lyx")"
S_STD="$(grep -ci 'signal' "$ROOT/std/lfd_parser.lyx")"
if [ "$S_SRC" -gt 0 ] && [ "$S_STD" -eq 0 ]; then
  ok "#2950 'signal' liest nur src/parser.lyx ($S_SRC Stellen), std/lfd_parser.lyx nicht -- in docs/lfd-ebnf.md als Abweichung vermerkt"
else
  no "#2950 die signal-Lage hat sich geaendert (src=$S_SRC, std=$S_STD): docs/lfd-ebnf.md nachziehen"
fi

# ── #2952: pool und where ───────────────────────────────────────────────────
A="$(laeuft 'unit main;
import std.io;
import std.alloc;   // #3342: pool { } liegt auf std.alloc
fn main(): int64 { pool { PrintLn(1); } return 0; }')"
[ "$A" = "1" ] && ok "#2952 'pool { … }' uebersetzt und fuehrt den Rumpf aus" \
               || no "#2952 pool-Programm: '$A', erwartet 1"
grep -q '^PoolStmt  *=' "$ROOT/docs/ebnf.md" && ok "#2952 docs/ebnf.md definiert PoolStmt" \
                                        || no "#2952 docs/ebnf.md hat keine PoolStmt-Produktion"
grep -q 'PoolStmt' <<< "$(awk '/^Statement  *=/,/;$/' "$ROOT/docs/ebnf.md")" \
  && ok "#2952 die Statement-Aufzaehlung nennt PoolStmt" \
  || no "#2952 PoolStmt haengt in keiner Aufzaehlung"
A="$(laeuft 'unit main;
import std.io;
fn pruef(where: int64, value: int64): int64 { return where * 10 + value; }
fn main(): int64 {
    var where: int64 := 7;
    var value: int64 := 3;
    PrintLn(pruef(where, value));
    return 0;
}')"
[ "$A" = "73" ] && ok "#2952 'where' und 'value' sind gewoehnliche Bezeichner (73)" \
                || no "#2952 where/value als Bezeichner: '$A', erwartet 73"
# Die Gegenseite: die zurueckgebaute Klausel gibt es nicht mehr, und zwar als
# Fehler am Bezeichner -- nicht als stille Annahme.
if uebersetzt 'unit main;
fn main(): int64 { var x: int64 where value >= 0 := 1; return 0; }'; then
  no "#2952 'var x: int64 where value >= 0' uebersetzt -- die Klausel ist wieder da, ohne Codegen?"
else
  if grep -q "undefined symbol 'where'" "$TMP/t.log"; then
    ok "#2952 die where-Klausel wird als unbekannter Bezeichner abgewiesen, nicht still angenommen"
  else
    no "#2952 where-Klausel abgewiesen, aber mit anderer Meldung: $(grep -iE 'error' "$TMP/t.log" | head -1)"
  fi
fi
for sym in TK_WHERE NK_WHERE SNK_WHERE TK_VALUE; do
  if grep -rn "$sym" --include=*.lyx "$ROOT/src" | grep -vE '^\S+:[0-9]+:\s*//' | grep -q .; then
    no "#2952 $sym wird noch benutzt -- halbe Umsetzung zurueck"
  else
    ok "#2952 $sym ist zurueckgebaut (nur noch als Kommentar vermerkt)"
  fi
done

# ── #2951: die zweite Liste ist weg ─────────────────────────────────────────
if grep -q 'start step then value widget wraps' "$ROOT/docs/ebnf.md"; then
  no "#2951 die zweite Liste weicher Woerter steht noch in docs/ebnf.md"
else
  ok "#2951 docs/ebnf.md fuehrt die weichen Woerter nur noch an einer Stelle"
fi
if grep -q 'WEICHE Schluesselwoerter: der Lexer kennt sie' "$ROOT/docs/ebnf.md"; then
  no "#2951 die falsche Begruendung 'der Lexer kennt sie' steht noch in docs/ebnf.md"
else
  ok "#2951 die Begruendung 'der Lexer kennt sie' ist richtiggestellt"
fi
# Sie war falsch, weil nur 'char' in der Lexertabelle steht. Beide Seiten:
LEX=0
for w in asm defer form layout limit range widget wraps; do
  grep -q "_lexMatchKw(src, start, len, \"$w\")" "$ROOT/src/lexer.lyx" && LEX=$((LEX+1))
done
if [ "$LEX" -eq 0 ]; then ok "#2951 keines der acht weichen Woerter steht in der Lexertabelle"
else no "#2951 $LEX weiche Woerter stehen doch in der Lexertabelle"; fi
grep -q '_lexMatchKw(src, start, len, "char")' "$ROOT/src/lexer.lyx" \
  && ok "#2951 'char' steht in der Lexertabelle und ist dennoch Bezeichner -- der Sonderfall" \
  || no "#2951 'char' steht nicht mehr in der Lexertabelle: 2.2 nachziehen"
# Die zehn Woerter ohne jede Rolle.
OHNE=0
# `step` ist mit #2832 aus dieser Gruppe heraus: es hat jetzt eine Stelle
# (_parseSchrittweite) und steht deshalb in der Tabelle von 2.2.
for w in end from key loop next of start then value; do
  # #3167: `value` ist der FELDNAME von ResultInt64 (Fehlerweitergabe `e?` liest ihn ueber
  # _resultFeldOff / cg_getFieldOffset). Das ist keine Rolle als Schluesselwort -- nur diese
  # beiden Nachschlagestellen sind ausgenommen, jede andere Stelle bleibt ein Befund.
  # #3754: `_evZahl("value"c` ist ein JSON-Feldname im Evidenzbericht.
  grep -rn "\"$w\"c" "$ROOT/src" --include=*.lyx | grep -v '_resultFeldOff("value"c\|cg_getFieldOffset([A-Za-z]*, "value"c\|_evZahl("value"c' | grep -q . && { echo "   '$w' kommt im Quellbaum vor"; OHNE=$((OHNE+1)); }
done
if [ "$OHNE" -eq 0 ]; then ok "#2951 die neun verbliebenen Woerter der alten Liste haben im Quellbaum keine Stelle"
else no "#2951 $OHNE der neun Woerter kommen doch vor -- 2.2 nachziehen"; fi
# Gegenprobe zu #2832: `step` HAT jetzt eine Stelle, und zwar genau eine.
grep -q 'fn _parseSchrittweite' "$ROOT/src/parser.lyx" \
  && ok "#2832 'step' hat eine benannte Stelle im Parser (_parseSchrittweite)" \
  || no "#2832 'step' steht in 2.2, hat aber keine Stelle im Parser"
grep -q '| `step` |' "$ROOT/docs/ebnf.md" \
  && ok "#2832 'step' steht in der Tabelle der weichen Woerter (2.2)" \
  || no "#2832 'step' fehlt in der Tabelle der weichen Woerter"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
