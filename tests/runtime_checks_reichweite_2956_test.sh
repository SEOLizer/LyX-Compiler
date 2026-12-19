#!/usr/bin/env bash
# tests/runtime_checks_reichweite_2956_test.sh — #2956.
#
# `--runtime-checks` wurde in `--help` als "Runtime-Assertions (bounds, null,
# zero) fuer DO-178C" gefuehrt. Gemessen deckt der Schalter den INDIZIERTEN
# Zugriff und den Nullzeiger, nicht aber die Grenze eines ROHzugriffs ueber
# peek*/poke* -- und das ist die Zugriffsform, mit der der Compiler selbst
# praktisch ausschliesslich arbeitet (10 795 Stellen in src/**).
#
# Der Test schreibt BEIDE Seiten fest, auch die Luecke:
#   feld[9] mit --runtime-checks MUSS abbrechen,
#   peek64(@feld + 9*8) darf es ausdruecklich NICHT.
# Letzteres ist kein Wunsch, sondern die Eigenschaft einer rohen Adresse: sie
# traegt keine Grenze. Festgeschrieben ist es, damit die Luecke nicht spaeter
# als Regression gemeldet wird -- und damit auffaellt, wenn jemand sie
# schliesst, ohne die Doku nachzuziehen.
#
# Wenn eine pruefbare Form kommt (Basis und Laenge zusammen, siehe #2956), wird
# dieser Test absichtlich rot: dann gehoeren Erwartung, --help und docs/ebnf.md 20.1
# in einem Zug nachgezogen.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
RC=0   # set -u: lauf() setzt es, die Pruefungen lesen es
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

bau() {  # $1 Name, $2 Quelltext, $3... zusaetzliche lyxc-Argumente
  local name="$1"; shift
  local quelle="$1"; shift
  rm -f "$TMP/$name"
  printf '%s\n' "$quelle" > "$TMP/$name.lyx"
  ( cd "$ROOT" && "$LYXC" "$TMP/$name.lyx" --std-path=. "$@" -o "$TMP/$name" ) >"$TMP/$name.log" 2>&1
  [ -x "$TMP/$name" ]
}
# Ausgabe UND Rueckgabewert: `A="$(lauf x)"` wuerde die Funktion in einer
# Subshell laufen lassen, ein dort gesetztes RC waere danach weg (gemessen:
# rc=0 bei einem Programm, das mit rc=1 abbricht). Darum geht der Wert ueber
# eine Datei.
lauf() {  # $1 Name -> Ausgabe auf stdout, Rueckgabewert in $TMP/rc
  ( ulimit -v 4000000; timeout 30 "$TMP/$1" ) 2>&1
  echo "${PIPESTATUS[0]:-0}" > /dev/null
}
starte() {  # $1 Name -> setzt A und RC
  A="$( ( ulimit -v 4000000; timeout 30 "$TMP/$1" ) 2>&1; echo "RC=$?" )"
  RC="${A##*RC=}"
  A="${A%RC=*}"
  A="${A%$'\n'}"
}

INDEX='unit main;
import std.io;
fn main(): int64 {
    var feld: int64[4];
    feld[0] := 1;
    var i: int64 := 9;
    var a: int64 := feld[i];
    PrintLn(a);
    return 0;
}'
ROH='unit main;
import std.io;
fn main(): int64 {
    var feld: int64[4];
    feld[0] := 1;
    var basis: int64 := @feld;
    var b: int64 := peek64(basis + 9 * 8);
    poke64(basis + 9 * 8, 4711);
    PrintLn("rohzugriff-durch");
    return 0;
}'
NULLFALL='unit main;
import std.io;
fn main(): int64 {
    var c: int64 := peek64(0);
    PrintLn(c);
    return 0;
}'

# ── Seite 1: der indizierte Zugriff wird gefangen ──────────────────────────
if bau index "$INDEX" --runtime-checks; then
  starte index
  if [ "$RC" != "0" ] && printf '%s' "$A" | grep -q "index out of bounds"; then
    ok "#2956 feld[9] auf int64[4] bricht mit --runtime-checks ab (rc=$RC, \"index out of bounds\")"
  else
    no "#2956 feld[9] mit --runtime-checks: rc=$RC, Ausgabe '$A'"
  fi
else
  no "#2956 das Indexprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/index.log" | head -1)"
fi

# Die Gegenseite des Schalters: OHNE ihn laeuft derselbe Zugriff durch. Sonst
# wuerde der Test oben auch dann gruen, wenn die Pruefung immer an waere -- und
# der Schalter waere ohne Wirkung.
if bau index_ohne "$INDEX"; then
  starte index_ohne
  if [ "$RC" = "0" ]; then
    ok "#2956 derselbe Zugriff OHNE --runtime-checks laeuft durch -- der Schalter wirkt"
  else
    no "#2956 feld[9] bricht auch ohne --runtime-checks ab (rc=$RC) -- dann misst die Pruefung oben nicht den Schalter"
  fi
else
  no "#2956 das Indexprogramm ohne Schalter uebersetzt nicht"
fi

# ── Seite 2: der Rohzugriff wird NICHT gefangen (festgeschriebene Luecke) ──
if bau roh "$ROH" --runtime-checks; then
  starte roh
  if [ "$RC" = "0" ] && printf '%s' "$A" | grep -q "rohzugriff-durch"; then
    ok "#2956 peek64/poke64 weit hinter dem Feld laufen mit --runtime-checks durch -- die Grenze eines Rohzugriffs wird NICHT geprueft"
  else
    no "#2956 der Rohzugriff bricht jetzt ab (rc=$RC, '$A') -- wenn das gewollt ist: --help und docs/ebnf.md 20.1 nachziehen und diese Erwartung umdrehen"
  fi
else
  no "#2956 das Rohzugriffsprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/roh.log" | head -1)"
fi

# ── Seite 3: der Nullfall greift auch bei peek ─────────────────────────────
if bau nullfall "$NULLFALL" --runtime-checks; then
  starte nullfall
  if [ "$RC" != "0" ] && printf '%s' "$A" | grep -q "null pointer"; then
    ok "#2956 peek64(0) bricht mit --runtime-checks ab (rc=$RC, \"null pointer\") -- die NULLpruefung greift bei peek"
  else
    no "#2956 peek64(0) mit --runtime-checks: rc=$RC, Ausgabe '$A'"
  fi
else
  no "#2956 das Nullprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/nullfall.log" | head -1)"
fi

# ── Die Zusage in --help und in docs/ebnf.md muss die Reichweite nennen ─────────
H="$( cd "$ROOT" && "$LYXC" --help 2>&1 )"
printf '%s' "$H" | grep -q -- '--runtime-checks' \
  && ok "--help nennt --runtime-checks" || no "--help nennt --runtime-checks nicht"
if printf '%s' "$H" | grep -qiE 'peek.*poke|poke'; then
  ok "--help benennt peek*/poke* als ausserhalb der Pruefung"
else
  no "--help benennt die Reichweite nicht -- der Satz liest sich als Zusage ueber Speicherzugriffe"
fi
grep -q 'runtime-checks`, Reichweite' "$ROOT/docs/ebnf.md" \
  && ok "docs/ebnf.md 20.1 fuehrt die Reichweite als eigene Zeile" \
  || no "docs/ebnf.md 20.1 fuehrt die Reichweite nicht"
grep -q 'make singularity' "$ROOT/docs/ebnf.md" \
  && ok "docs/ebnf.md nennt die Fixpunktpruefung als das Mittel, das die Rohzugriffe erfasst" \
  || no "docs/ebnf.md nennt die Fixpunktpruefung an dieser Stelle nicht"

# Die Zahl aus der Doku gegen den Baum: sie darf nicht verrotten. Geprueft wird
# die Groessenordnung, nicht die letzte Stelle -- eine exakte Zahl waere nach
# dem naechsten Commit falsch und der Test ein Wartungsposten.
DATEIEN="$(find "$ROOT/src" -name '*.lyx' | wc -l)"
ROHZAHL="$(find "$ROOT/src" -name '*.lyx' -exec grep -hoE '\b(peek|poke)(8|16|32|64)\(' {} + | wc -l)"
if [ "$ROHZAHL" -gt 8000 ] && [ "$ROHZAHL" -lt 20000 ]; then
  ok "der Compilerkern nutzt weiter zehntausend Rohzugriffe ($ROHZAHL in $DATEIEN Dateien) -- die Begruendung der Doku gilt"
else
  no "der Compilerkern nutzt $ROHZAHL Rohzugriffe -- die Zahl in docs/ebnf.md 20.1 (10 795) nachmessen"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
