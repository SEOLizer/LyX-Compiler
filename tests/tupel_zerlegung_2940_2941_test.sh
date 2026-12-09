#!/usr/bin/env bash
# tests/tupel_zerlegung_2940_2941_test.sh
#
# #2940 — `var a, b := f();` auf MODULEBENE wurde angenommen und ersatzlos
#   verworfen: keiner der beiden Namen entstand, gemeldet wurde nichts. Der
#   Fehler fiel erst an der LESESTELLE als 'undefined symbol' an. Wurde keiner
#   der Namen gelesen, uebersetzte das Programm fehlerfrei und lief.
#
# #2941 — die Zerlegung nahm JEDEN Ausdruck als rechte Seite an. `var a, b := 7;`
#   gab a=7 und b still 0; mit `"x"c` hielt a einen Zeiger und b eine Null,
#   beide als int64. Eine falsche ANZAHL Namen fiel auf (drei Namen: Parse
#   error), die falsche FORM der rechten Seite nicht.
#
# BEIDE SEITEN werden gemessen (CLAUDE.md): eine Verschaerfung, die nur zeigt,
# dass die kaputten Formen jetzt abgewiesen werden, waere auch von einer viel
# zu weiten Ablehnung erfuellt. Darum steht hinter jeder Ablehnung eine
# gueltige Form, die WEITER UEBERSETZT UND DEN RICHTIGEN WERT LIEFERT.
#
# Nachgewiesen wird die WIRKUNG, nicht der Meldungstext: kein Erzeugnis bei
# den abgewiesenen Formen, und bei den gueltigen die ausgegebenen ZAHLEN.
# Ein Test auf das Vorhandensein einer Meldung waere blind fuer eine Meldung,
# die immer kommt (#1137).
#
# Unentscheidbare Faelle bleiben ausdruecklich ERLAUBT (fail-open, CLAUDE.md):
# ein Builtin wie `sys_open` liefert fd UND err, seine Rueckgabeform steht
# nicht im Baum. Deshalb prueft dieser Test auch, dass tests/lx21_tworet_test.lyx
# weiter uebersetzt — sonst waere der Fix eine Sperre fuer jede
# Mehrfachrueckgabe ueber Unit- und Builtin-Grenzen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cd "$ROOT" || exit 1

# uebersetzt eine Quelle; setzt AUS (Programmausgabe) und ERZEUGT (0/1)
baue() {
  local name="$1"
  rm -f "$TMP/$name.bin"
  MELD="$("$LYXC" "$TMP/$name.lyx" -o "$TMP/$name.bin" --std-path=. 2>&1)"
  if [ -x "$TMP/$name.bin" ]; then ERZEUGT=1; AUS="$("$TMP/$name.bin" 2>&1)"; RC=$?
  else ERZEUGT=0; AUS=""; RC=-1; fi
}

# ---------------------------------------------------------------- #2940
# Seite A: Modulebene wird abgewiesen -- und zwar AN DER DEKLARATION,
# auch dann, wenn kein Name gelesen wird (das war der Fall, der bis
# 1.2.62A fehlerfrei uebersetzte und damit den Befund verdeckte).
cat > "$TMP/mod_gelesen.lyx" <<'LYX'
fn zwei(): (int64, int64) { return (3, 4); }
var g1, g2 := zwei();
fn main(): int64 { return g1; }
LYX
baue mod_gelesen
if [ "$ERZEUGT" -eq 0 ]; then ok "#2940 Modulebene mit Lesestelle: kein Erzeugnis"
else no "#2940 Modulebene mit Lesestelle" "uebersetzte trotzdem"; fi

cat > "$TMP/mod_ungelesen.lyx" <<'LYX'
fn zwei(): (int64, int64) { return (3, 4); }
var g1, g2 := zwei();
fn main(): int64 { return 5; }
LYX
baue mod_ungelesen
if [ "$ERZEUGT" -eq 0 ]; then ok "#2940 Modulebene ohne Lesestelle: kein Erzeugnis"
else no "#2940 Modulebene ohne Lesestelle" "uebersetzte trotzdem (rc=$RC) -- genau die Gegenprobe, die den Befund verdeckte"; fi

# Die Meldung muss an der DEKLARATION haengen (Zeile 2), nicht an der
# Lesestelle: 'undefined symbol' in Zeile 3 nennt eine Ursache, die der
# Melder dort nicht hat.
if echo "$MELD" | grep -q 'line 2'; then ok "#2940 Meldung an der Deklaration (Zeile 2)"
else no "#2940 Meldung an der Deklaration" "Zeile 2 kommt in der Meldung nicht vor: $MELD"; fi

# Seite B: im Rumpf bleibt dieselbe Zerlegung erlaubt und liefert die WERTE.
cat > "$TMP/rumpf_ok.lyx" <<'LYX'
fn zwei(): (int64, int64) { return (3, 4); }
fn main(): int64 { var a, b := zwei(); PrintLn(a); PrintLn(b); return 0; }
LYX
baue rumpf_ok
if [ "$ERZEUGT" -eq 1 ] && [ "$AUS" = "3
4" ]; then ok "#2940 Gegenprobe Rumpf: 3 und 4"
else no "#2940 Gegenprobe Rumpf" "erwartet 3/4, bekommen: '$AUS' (erzeugt=$ERZEUGT)"; fi

# ---------------------------------------------------------------- #2941
# Seite A: jede rechte Seite ohne zweite Haelfte wird abgewiesen.
# Je Fall der WERT, den sie bis 1.2.62A still erzeugt hat.
zahl_fall() {  # name, quelltext, was es vorher gab
  cat > "$TMP/$1.lyx" <<LYX
fn zwei(): (int64, int64) { return (3, 4); }
fn main(): int64 { var a, b := $2; PrintLn(a); PrintLn(b); return 0; }
LYX
  baue "$1"
  if [ "$ERZEUGT" -eq 0 ]; then ok "#2941 rechte Seite '$2' abgewiesen"
  else no "#2941 rechte Seite '$2'" "uebersetzte und gab '$AUS' (vorher: $3)"; fi
}
zahl_fall lit_int  '7'        'a=7,   b=0'
zahl_fall rechnung '1 + 2'    'a=3,   b=0'
zahl_fall lit_str  '"x"c'     'a=Zeiger, b=0'
zahl_fall fnname   'zwei'     'a=Codeadresse, b=0'

# Der Aufruf einer EINWERTIGEN Funktion braucht eine eigene Quelle: in der
# Vorlage oben ist nur `zwei` deklariert, ein `eins()` dort waere schon als
# 'undefined symbol' abgewiesen -- der Test waere gruen, ohne zu messen,
# was er messen soll.
cat > "$TMP/einwert2.lyx" <<'LYX'
fn eins(): int64 { return 9; }
fn main(): int64 { var a, b := eins(); PrintLn(a); PrintLn(b); return 0; }
LYX
baue einwert2
if [ "$ERZEUGT" -eq 0 ]; then ok "#2941 Aufruf mit EINEM Rueckgabewert abgewiesen"
else no "#2941 Aufruf mit EINEM Rueckgabewert" "uebersetzte und gab '$AUS' (vorher a=9, b=0)"; fi

# Seite B: die gueltigen Formen bleiben und liefern die richtigen WERTE.
cat > "$TMP/paar_lit.lyx" <<'LYX'
fn main(): int64 { var a, b := (3, 4); PrintLn(a); PrintLn(b); return 0; }
LYX
baue paar_lit
if [ "$ERZEUGT" -eq 1 ] && [ "$AUS" = "3
4" ]; then ok "#2941 Gegenprobe Tupelausdruck (3, 4): 3 und 4"
else no "#2941 Gegenprobe Tupelausdruck" "erwartet 3/4, bekommen: '$AUS' (erzeugt=$ERZEUGT)"; fi

cat > "$TMP/verwurf.lyx" <<'LYX'
fn zwei(): (int64, int64) { return (3, 4); }
fn main(): int64 { var _, b := zwei(); PrintLn(b); return 0; }
LYX
baue verwurf
if [ "$ERZEUGT" -eq 1 ] && [ "$AUS" = "4" ]; then ok "#2941 Gegenprobe Verwurf (#1697): 4"
else no "#2941 Gegenprobe Verwurf (#1697)" "erwartet 4, bekommen: '$AUS' (erzeugt=$ERZEUGT)"; fi

# Seite C: unentscheidbar bleibt ERLAUBT. sys_open ist ein Builtin mit zwei
# Rueckgabewerten; seine Form steht nicht im Baum. Faellt dieser Fall durch,
# ist der Fix eine Sperre fuer jede Mehrfachrueckgabe an einer Grenze.
if [ -f tests/lx21_tworet_test.lyx ]; then
  rm -f "$TMP/lx21.bin"
  if "$LYXC" tests/lx21_tworet_test.lyx -o "$TMP/lx21.bin" --std-path=. >/dev/null 2>&1 \
     && [ -x "$TMP/lx21.bin" ]; then
    ok "#2941 Builtin mit zwei Rueckgaben bleibt erlaubt (fail-open)"
  else
    no "#2941 Builtin mit zwei Rueckgaben" "tests/lx21_tworet_test.lyx uebersetzt nicht mehr"
  fi
else
  no "#2941 Builtin-Gegenprobe" "tests/lx21_tworet_test.lyx fehlt -- die Gegenprobe braucht sie"
fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
