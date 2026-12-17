#!/usr/bin/env bash
# tests/formatstring_import_3435_test.sh — #3435: @formatstring an IMPORTIERTEN Funktionen und
# an Methodenaufrufen. Vorher wurde ein falsches Format dort nicht geprueft: der Aufruf
# uebersetzte und scheiterte erst zur Laufzeit an StrFormat (fail-open ueber die
# Modulgrenze). Gemessen wird beidseitig: das falsche Format wird am Aufruf gemeldet, das
# richtige uebersetzt UND liefert die richtige Ausgabe; ein Parameter ohne Marke bleibt
# ungeprueft (die Marke, nicht der Name, entscheidet).
# Vor dem Fix: die falschen Faelle uebersetzen mit rc 0 (Gegenprobe unten zeigt es).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Modul: Funktion und Klasse mit @formatstring-Parameter an Index 1 (nicht 0).
cat > "$TMP/fmod3435.lyx" <<'E'
import std.string;
import std.io;
pub fn Log(a: int64, @formatstring fmt: pchar, x: int64, y: int64): int64 {
  PrintStrLn(StrFormat(fmt, x, y, 0, 0, 0)); return a;
}
pub fn Roh(a: int64, fmt: pchar, x: int64, y: int64): int64 {
  PrintStrLn(StrFormat(fmt, x, y, 0, 0, 0)); return a;
}
pub type Protok = class {
  n: int64;
  fn Schreib(a: int64, @formatstring fmt: pchar, x: int64): int64 {
    PrintStrLn(StrFormat(fmt, x, 0, 0, 0, 0)); return a;
  }
};
E

uebersetze() { # name, rumpf -> rc; Meldung in $TMP/log
  printf 'import fmod3435;\nimport std.io;\nfn main(): int64 { %s return 0; }\n' "$2" > "$TMP/$1.lyx"
  (cd "$TMP" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/log" 2>&1)
}

# --- importierte Funktion
uebersetze imp_richtig 'Log(1, "a=%d b=%x %%"c, 5, 255);'
if [ $? -eq 0 ] && [ "$("$TMP/imp_richtig")" = "a=5 b=ff %" ]; then ok "importierte Funktion: richtiges Format uebersetzt und druckt a=5 b=ff %"
else no "importierte Funktion, richtiges Format" "$(head -3 "$TMP/log")"; fi

check_falsch() { # name, rumpf, erwarteter Meldungstext
  uebersetze "$1" "$2"; rc=$?
  if [ $rc -ne 0 ] && grep -q "Log: $3" "$TMP/log"; then ok "importierte Funktion falsch: $1 meldet '$3'"
  else no "importierte Funktion falsch: $1" "rc=$rc, $(head -2 "$TMP/log")"; fi
}
check_falsch unbekannt 'Log(1, "%z"c, 1, 2);' "unbekannter Spezifizierer"
check_falsch zuviele   'Log(1, "%d %d %d"c, 1, 2);' "mehr Platzhalter als Argumente"
check_falsch sganz     'Log(1, "%s"c, 7, 2);' "\`%s\` bekommt eine Ganzzahl"

# Gegenseite: ohne Marke wird nichts geprueft (Roh uebersetzt, obwohl das Format falsch ist)
uebersetze roh 'Roh(1, "%z"c, 1, 2);'
if [ $? -eq 0 ]; then ok "importierte Funktion ohne @formatstring: ungeprueft (Roh uebersetzt)"
else no "Roh ohne Marke" "$(head -2 "$TMP/log")"; fi

# --- Methodenaufruf an einer importierten Klasse
uebersetze meth_richtig 'var p: Protok := new Protok(); p.Schreib(1, "x=%d"c, 9);'
if [ $? -eq 0 ] && [ "$("$TMP/meth_richtig")" = "x=9" ]; then ok "Methode importierter Klasse: richtiges Format uebersetzt und druckt x=9"
else no "Methode, richtiges Format" "$(head -3 "$TMP/log")"; fi

uebersetze meth_falsch 'var p: Protok := new Protok(); p.Schreib(1, "%z"c, 9);'
if [ $? -ne 0 ] && grep -q "Schreib: unbekannter Spezifizierer" "$TMP/log"; then ok "Methode falsch: meldet 'Schreib: unbekannter Spezifizierer'"
else no "Methode falsch" "$(head -2 "$TMP/log")"; fi

# --- Methode einer Klasse in DIESER Datei (Weg 1 der Arity-Pruefung)
printf 'import std.io;\ntype L = class {\n  fn Schreib(a: int64, @formatstring fmt: pchar, x: int64): int64 { PrintStrLn(StrFormat(fmt, x, 0, 0, 0, 0)); return a; }\n};\nfn main(): int64 { var l: L := new L(); l.Schreib(1, "%%z"c, 3); return 0; }\n' > "$TMP/lok.lyx"
(cd "$TMP" && timeout 100 "$LYXC" --std-path="$ROOT" "$TMP/lok.lyx" -o "$TMP/lok" >"$TMP/log" 2>&1)
if [ $? -ne 0 ] && grep -q "Schreib: unbekannter Spezifizierer" "$TMP/log"; then ok "lokale Klasse: falsches Format gemeldet"
else no "lokale Klasse" "$(head -2 "$TMP/log")"; fi

echo "$PASS PASS, $FAIL FAIL"; [ $FAIL -eq 0 ]
