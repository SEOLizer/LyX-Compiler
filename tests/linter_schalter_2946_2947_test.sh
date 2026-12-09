#!/usr/bin/env bash
# tests/linter_schalter_2946_2947_test.sh
#
# #2946 — Der Linter lief nirgends: `enableLint` stand in beiden Init-Pfaden
#   auf false, im Makefile kam `--lint` nicht vor, in .github/ auch nicht. Die
#   eigene Quelle war nie gelintet; `--lint-only` auf src/lyxc.lyx gab 106
#   Warnungen, davon 77 aus einer einzigen Stilregel (W009). Die acht W001 --
#   das, was man wirklich wissen will -- gingen darin unter.
#
# #2947 — W002 war unerreichbar, `--warn-all` setzte ein Feld, das niemand las,
#   zwei Schalter fehlten in --help, und `--warnings-as-errors` brach ohne eine
#   Zeile Begruendung ab (im Bauprotokoll "ein paar Hinweise", danach fehlte das
#   Erzeugnis).
#
# Gemessen wird die WIRKUNG, nicht das Vorhandensein: welche Codes kommen,
# welche nicht, was am Erzeugnis passiert, und ob die Zahl von `make lint`
# sich bewegt, wenn eine Fundstelle eingebaut wird. Ein Ziel, das nur "lint
# ausgefuehrt" meldet, ist ein Vorhandenseins-Test und damit blind.
#
# BEIDE SEITEN, ueberall: zu jeder Meldung, die kommen MUSS, steht der Fall,
# in dem sie NICHT kommen darf. Eine Schweregradtrennung, die nur zeigt, dass
# Stilregeln schweigen, waere auch von einem ganz abgeschalteten Linter
# erfuellt.
#
# Dieser Test benutzt ausschliesslich freie Funktionen -- urspruenglich, weil
# der Linter keine Klassenmethode betrat (#2958, seit 1.2.62C behoben), heute,
# weil die Schalterwirkung von der Knotenart unabhaengig ist. Der Abstieg hat
# seinen eigenen Test: tests/linter_klassenmethoden_2958_test.sh.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

# ---------------------------------------------------------------- #2947.1 W002
cat > "$TMP/p.lyx" <<'LYX'
fn MitParam(unbenutzt: int64, benutzt: int64): int64 { return benutzt; }
fn main(): int64 { PrintLn(MitParam(1, 2)); return 0; }
LYX
M="$("$LYXC" "$TMP/p.lyx" --lint-only --std-path=. 2>&1 >/dev/null)"
case "$M" in
  *"W002 unused parameter"*) ok "#2947 W002 meldet den unbenutzten Parameter" ;;
  *) no "#2947 W002" "keine W002-Meldung: $(printf '%s' "$M" | grep -E 'W[0-9]{3}' || echo '(gar keine Warnung)')" ;;
esac
# Die Zeile muss stimmen -- die Meldung soll zur Deklaration fuehren.
case "$M" in
  *":1: W002"*) ok "#2947 W002 nennt Zeile 1" ;;
  *) no "#2947 W002 nennt Zeile 1" "$(printf '%s' "$M" | grep W002)" ;;
esac

# Gegenseite: ein BENUTZTER Parameter darf nicht gemeldet werden. Ohne diese
# Haelfte waere der Test auch von "melde jeden Parameter" erfuellt -- und genau
# dagegen war die alte Lesemarkierung einmal die Umgehung.
cat > "$TMP/q.lyx" <<'LYX'
fn Beide(a: int64, b: int64): int64 { return a + b; }
fn main(): int64 { PrintLn(Beide(1, 2)); return 0; }
LYX
M2="$("$LYXC" "$TMP/q.lyx" --lint-only --std-path=. 2>&1 >/dev/null)"
case "$M2" in
  *W002*) no "#2947 benutzter Parameter schweigt" "meldet trotzdem: $(printf '%s' "$M2" | grep W002)" ;;
  *) ok "#2947 benutzter Parameter schweigt" ;;
esac

# ---------------------------------------------------------------- #2947.2 --warn-all
cat > "$TMP/s.lyx" <<'LYX'
fn main(): int64 {
  var unbenutzt: int64 := 1;
  var nieGeaendert: int64 := 2;
  PrintLn(nieGeaendert);
  return 0;
}
LYX
D="$("$LYXC" "$TMP/s.lyx" --lint-only --std-path=. 2>&1 >/dev/null)"
W="$("$LYXC" "$TMP/s.lyx" --lint-only --warn-all --std-path=. 2>&1 >/dev/null)"
case "$D" in
  *W001*) ok "#2946 Defektkandidat W001 kommt ohne Schalter" ;;
  *) no "#2946 W001 ohne Schalter" "fehlt -- die Gruppierung unterdrueckt zu viel" ;;
esac
case "$D" in
  *W009*) no "#2946 Stilregel W009 schweigt ohne Schalter" "meldet trotzdem" ;;
  *) ok "#2946 Stilregel W009 schweigt ohne Schalter" ;;
esac
case "$W" in
  *W009*) ok "#2947 --warn-all holt W009 dazu (der Schalter WIRKT)" ;;
  *) no "#2947 --warn-all wirkt" "W009 kommt auch mit Schalter nicht" ;;
esac
case "$W" in
  *W001*) ok "#2947 --warn-all verliert W001 nicht" ;;
  *) no "#2947 --warn-all verliert W001 nicht" "W001 fehlt mit Schalter" ;;
esac

# ---------------------------------------------------------------- #2947.3 Hilfe
H="$("$LYXC" --help 2>&1)"
case "$H" in
  *"--warn-all"*) ok "#2947 --warn-all steht in --help" ;;
  *) no "#2947 --warn-all in --help" "fehlt" ;;
esac
case "$H" in
  *"--warnings-as-errors"*) ok "#2947 --warnings-as-errors steht in --help" ;;
  *) no "#2947 --warnings-as-errors in --help" "fehlt" ;;
esac

# ---------------------------------------------------------------- #2947.4 Abbruch
rm -f "$TMP/s.bin"
A="$("$LYXC" "$TMP/s.lyx" --lint --warnings-as-errors -o "$TMP/s.bin" --std-path=. 2>&1)"
ARC=$?
case "$A" in
  *"--warnings-as-errors"*) ok "#2947 Abbruch nennt den Grund" ;;
  *) no "#2947 Abbruch nennt den Grund" "keine Begruendung in der Ausgabe: $A" ;;
esac
# Die WIRKUNG: kein Erzeugnis, rc != 0. Bis 1.2.61F war rc 1 und das
# Erzeugnis fehlte -- nur sagte es niemand.
if [ ! -e "$TMP/s.bin" ]; then ok "#2947 kein Erzeugnis bei --warnings-as-errors"
else no "#2947 kein Erzeugnis bei --warnings-as-errors" "Erzeugnis entstand trotzdem"; fi
if [ "$ARC" -ne 0 ]; then ok "#2947 rc != 0 bei --warnings-as-errors"
else no "#2947 rc != 0" "rc war 0"; fi

# Gegenseite: ein SAUBERES Programm mit --warnings-as-errors muss durchlaufen.
# Sonst waere der Abbruch von jeder Uebersetzung erfuellt.
cat > "$TMP/clean.lyx" <<'LYX'
fn main(): int64 { return 0; }
LYX
rm -f "$TMP/clean.bin"
"$LYXC" "$TMP/clean.lyx" --lint --warnings-as-errors -o "$TMP/clean.bin" --std-path=. >/dev/null 2>&1
if [ -x "$TMP/clean.bin" ]; then ok "#2947 sauberes Programm bricht nicht ab"
else no "#2947 sauberes Programm bricht nicht ab" "kein Erzeugnis -- der Abbruch greift zu weit"; fi

# Eine unterdrueckte Stilregel darf NICHT abbrechen: sie wird nicht ausgegeben,
# also waere der Abbruch einer ohne sichtbaren Grund.
cat > "$TMP/stil.lyx" <<'LYX'
fn main(): int64 { var nurGelesen: int64 := 2; PrintLn(nurGelesen); return 0; }
LYX
rm -f "$TMP/stil.bin"
"$LYXC" "$TMP/stil.lyx" --lint --warnings-as-errors -o "$TMP/stil.bin" --std-path=. >/dev/null 2>&1
if [ -x "$TMP/stil.bin" ]; then ok "#2947 unterdrueckte Stilregel bricht nicht ab"
else no "#2947 unterdrueckte Stilregel bricht nicht ab" "Abbruch ohne ausgegebene Warnung"; fi
# ... mit --warn-all dagegen schon, sonst waere der Schalter wirkungslos.
rm -f "$TMP/stil2.bin"
"$LYXC" "$TMP/stil.lyx" --lint --warn-all --warnings-as-errors -o "$TMP/stil2.bin" --std-path=. >/dev/null 2>&1
if [ ! -e "$TMP/stil2.bin" ]; then ok "#2947 mit --warn-all bricht dieselbe Stilregel ab"
else no "#2947 mit --warn-all bricht dieselbe Stilregel ab" "Erzeugnis entstand"; fi

# ---------------------------------------------------------------- #2946 make lint
# Die Zahl muss sich bewegen, wenn eine Fundstelle dazukommt. Eine Zahl, die
# immer gleich bleibt, ist kein Nachweis -- und ein Ziel, das nur "ausgefuehrt"
# meldet, haette dieselbe Luecke wie die Abdeckungspruefung vor #1112.
if [ -x tools/lint_bestand.sh ]; then
  cat > "$TMP/mess1.lyx" <<'LYX'
fn main(): int64 { return 0; }
LYX
  cat > "$TMP/mess2.lyx" <<'LYX'
fn main(): int64 { var eingebaut: int64 := 1; return 0; }
LYX
  Z1="$(QUELLEN="$TMP/mess1.lyx" bash tools/lint_bestand.sh 2>/dev/null | sed -n 's/^lint: \([0-9]*\) Warnung.*/\1/p')"
  Z2="$(QUELLEN="$TMP/mess1.lyx $TMP/mess2.lyx" bash tools/lint_bestand.sh 2>/dev/null | sed -n 's/^lint: \([0-9]*\) Warnung.*/\1/p')"
  if [ "${Z1:-x}" = "0" ]; then ok "#2946 lint-Ziel: saubere Quelle zaehlt 0"
  else no "#2946 lint-Ziel: saubere Quelle zaehlt 0" "zaehlte '$Z1'"; fi
  if [ "${Z2:-0}" -gt "${Z1:-0}" ] 2>/dev/null; then ok "#2946 lint-Ziel: Zahl steigt mit einer eingebauten Fundstelle ($Z1 -> $Z2)"
  else no "#2946 lint-Ziel: Zahl steigt" "$Z1 -> $Z2 -- die Zahl bewegt sich nicht, das Ziel misst nichts"; fi
  # Die Grenze muss am Ziel STEHEN, solange #2958 offen ist: wer die Zahl
  # zitiert, soll lesen, dass Klassenmethoden nicht darin vorkommen.
  if QUELLEN="$TMP/mess1.lyx" bash tools/lint_bestand.sh 2>/dev/null | grep -q '#2958'; then
    ok "#2946 lint-Ziel nennt seine Grenze (#2958)"
  else
    no "#2946 lint-Ziel nennt seine Grenze" "kein Hinweis auf #2958 in der Ausgabe"
  fi
else
  no "#2946 lint-Ziel" "tools/lint_bestand.sh fehlt oder ist nicht ausfuehrbar"
fi

# ---------------------------------------------------------------- Kopf und Form
# #2947: Der Kopf behauptete "Vollstaendiger Linter (W001-W020)" und listete
# zwanzig Codes als Leistungsumfang, waehrend sechs davon null Aufrufstellen
# hatten. Die Liste darf nicht wieder so lesen.
if grep -q 'Vollständiger Linter (W001-W020)' src/frontend/linter.lyx; then
  no "#2947 Kopf behauptet keine Vollstaendigkeit" "die alte Zeile steht wieder da"
else
  ok "#2947 Kopf behauptet keine Vollstaendigkeit"
fi
# W016 bleibt abgeschaltet, aber als benannter Schalter -- nicht als `&& 0 != 0`,
# das jemand beim Aufraeumen scharf schaltet.
# Gesucht ist die CODEZEILE, nicht der Kommentar, der die alte Form zitiert:
# ein Anker, der den eigenen Begleittext trifft, prueft nichts (#2947-Erfahrung
# aus genau diesem Test).
if grep -qE '^[[:space:]]*if \(used == 0 && 0 != 0\)' src/frontend/linter.lyx; then
  no "#2947 W016-Abschaltung ist benannt" "steht wieder als '&& 0 != 0'"
else
  ok "#2947 W016-Abschaltung ist benannt"
fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
