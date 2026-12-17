#!/usr/bin/env bash
# tests/formatstring_3311_test.sh — #3311: `@formatstring` vor einem Parameter.
# Eine Funktion, die ein Format an StrFormat durchreicht, markiert den
# Formatparameter; sema prueft Literal-Formate am Aufruf wie bei StrFormat
# (#3175). Beidseitig: ein richtiges Format uebersetzt UND liefert die Ausgabe
# (Wirkung), jedes falsche meldet; ohne die Marke prueft nichts (vorher war das
# bei jeder Durchreich-Funktion so: der Fehler kam erst zur Laufzeit).
# Der Formatparameter steht mit Absicht NICHT an Stelle 0 (Index-Fall).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

kopf='import std.string;
import std.io;
fn Log(a: int64, @formatstring fmt: pchar, x: int64, y: int64): int64 {
  PrintStrLn(StrFormat(fmt, x, y, 0, 0, 0)); return a;
}
fn Roh(a: int64, fmt: pchar, x: int64, y: int64): int64 {
  PrintStrLn(StrFormat(fmt, x, y, 0, 0, 0)); return a;
}
'
uebersetze() { # name, rumpf -> rc; Meldung in $TMP/log
  printf '%s\nfn main(): int64 { %s return 0; }\n' "$kopf" "$2" > "$TMP/$1.lyx"
  (cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/log" 2>&1)
}

uebersetze richtig 'Log(1, "a=%d b=%x %%"c, 5, 255);'
if [ $? -eq 0 ] && [ "$("$TMP/richtig")" = "a=5 b=ff %" ]; then ok "richtiges Format uebersetzt und druckt a=5 b=ff %"
else no "richtiges Format" "$(head -3 "$TMP/log")"; fi

check_falsch() { # name, rumpf, erwarteter Meldungstext
  uebersetze "$1" "$2"; rc=$?
  if [ $rc -ne 0 ] && grep -q "Log: $3" "$TMP/log"; then ok "falsch: $1 meldet '$3'"
  else no "falsch: $1" "rc=$rc, $(head -2 "$TMP/log")"; fi
}
check_falsch unbekannt 'Log(1, "%z"c, 1, 2);' "unbekannter Spezifizierer"
check_falsch einzeln   'Log(1, "100%"c, 1, 2);' "Format endet mit einem einzelnen"
check_falsch zuviele   'Log(1, "%d %d %d"c, 1, 2);' "mehr Platzhalter als Argumente"
check_falsch sganz     'Log(1, "%s"c, 7, 2);' "\`%s\` bekommt eine Ganzzahl"
check_falsch dstr      'Log(1, "%d"c, "x"c, 2);' "\`%d\`/\`%x\` bekommt eine Zeichenkette"

# Gegenseite: die Pruefung haengt an der Marke, nicht am Namen oder der Form.
uebersetze roh 'Roh(1, "%z"c, 1, 2);'
if [ $? -eq 0 ]; then ok "ohne @formatstring prueft sema nicht (Roh uebersetzt)"; else no "Roh" "$(head -2 "$TMP/log")"; fi
# Ein Format, das kein Literal ist, wird nicht beurteilt (fail-open).
uebersetze variabel 'var f: pchar := "%z"c; Log(1, f, 1, 2);'
if [ $? -eq 0 ]; then ok "Format als Variable: nicht entscheidbar, keine Meldung"; else no "variabel" "$(head -2 "$TMP/log")"; fi
# StrFormat selbst meldet wie vorher (#3175, Wortlaut unveraendert).
printf 'import std.string;\nfn main(): int64 { StrFormat("%%z"c, 1, 2, 3, 4, 5); return 0; }\n' > "$TMP/sf.lyx"
(cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/sf.lyx" -o "$TMP/sf" >"$TMP/log" 2>&1)
if [ $? -ne 0 ] && grep -q "StrFormat: unbekannter Spezifizierer" "$TMP/log"; then ok "StrFormat: Wortlaut unveraendert"; else no "StrFormat" "$(head -2 "$TMP/log")"; fi
# Das Attribut steht nur am Parameter; an der Funktion bleibt es unbekannt.
printf '@formatstring\nfn f(): int64 { return 0; }\nfn main(): int64 { return f(); }\n' > "$TMP/fn.lyx"
(cd "$ROOT" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/fn.lyx" -o "$TMP/fn" >"$TMP/log" 2>&1)
if [ $? -ne 0 ] && grep -q "unbekanntes Attribut" "$TMP/log"; then ok "@formatstring an der Funktion: unbekanntes Attribut"; else no "Attribut an Funktion" "$(head -2 "$TMP/log")"; fi
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL -eq 0 ]
