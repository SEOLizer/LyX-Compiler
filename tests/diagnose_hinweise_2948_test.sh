#!/usr/bin/env bash
# tests/diagnose_hinweise_2948_test.sh — #2948: zwei fehlende Hinweise.
#
# 1. Eine eigene Funktion verdeckt ein Builtin gleichen Namens VOLLSTAENDIG
#    (docs/ebnf.md 15.4, #2082) -- das ist festgelegt und gewollt. Zwei Absaetze
#    weiter in derselben Festlegung steht die Asymmetrie: eine Funktion einer
#    IMPORTIERTEN Unit verdeckt den Builtin NICHT (#2103). Derselbe Quelltext
#    bedeutet damit etwas anderes, je nachdem wo er steht; wer eine Funktion
#    in eine Unit verschiebt, aendert still die Bedeutung jedes Aufrufs. Bis
#    1.2.62A fiel dazu kein Wort, auch nicht mit --lint.
#
#    Dieser Test haelt BEIDE Seiten der Asymmetrie fest -- die ist heute von
#    keinem anderen Test gedeckt. Gemessen wird nicht nur der Hinweis, sondern
#    auch der WERT: 42 aus der eigenen Funktion, 3 aus dem Builtin.
#
# 2. `--target=linux --format=pe` lief stillschweigend durch und erzeugte ein
#    PE32+. Das Format gewann, ohne dass es jemand sagte. Der Abbruch kam --
#    wenn ueberhaupt -- spaeter und aus einem ANDEREN Grund (rohe
#    Linux-Syscalls im PE, #2519); wer den liest, sucht den Fehler bei den
#    Syscalls statt bei seiner Befehlszeile.
#
#    STAND 2026-12-09: der Folgefehler aus #2519 trat beim Nachmessen gar
#    nicht mehr auf -- `--target=linux --format=pe` uebersetzte mit rc 0 zu
#    einem PE32+. Die Lage war also noch stiller als im Issue beschrieben.
#
# Beide Seiten, ueberall: zu jeder Meldung steht der Fall, in dem sie NICHT
# kommen darf. Eine Widerspruchspruefung, die auch `--target=win64 --format=pe`
# abweist, waere von einer Pruefung auf "Format genannt" nicht zu unterscheiden.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

# ------------------------------------------------- 1a. eigene Unit: Hinweis + 42
cat > "$TMP/eigen.lyx" <<'LYX'
fn StrLen(s: pchar): int64 { return 42; }

fn main(): int64 {
  PrintLn(StrLen("abc"c));
  return 0;
}
LYX
rm -f "$TMP/eigen.bin"
MELD="$("$LYXC" "$TMP/eigen.lyx" -o "$TMP/eigen.bin" --std-path=. 2>&1)"
case "$MELD" in
  *"verdeckt das Builtin"*) ok "#2948 eigene Funktion: Hinweis kommt" ;;
  *) no "#2948 eigene Funktion: Hinweis" "kein Hinweis in der Ausgabe" ;;
esac
case "$MELD" in
  *"'StrLen'"*) ok "#2948 Hinweis nennt den Namen" ;;
  *) no "#2948 Hinweis nennt den Namen" "'StrLen' steht nicht in der Meldung" ;;
esac
# Hinweis, NICHT Fehler: das Erzeugnis muss entstehen und die eigene Funktion
# gewinnen. Die Sprache erlaubt die Verdeckung ausdruecklich.
if [ -x "$TMP/eigen.bin" ]; then
  W="$("$TMP/eigen.bin" 2>&1)"
  if [ "$W" = "42" ]; then ok "#2948 eigene Funktion gewinnt weiter (42)"
  else no "#2948 eigene Funktion gewinnt weiter" "erwartet 42, bekommen '$W'"; fi
else
  no "#2948 Hinweis ist kein Fehler" "kein Erzeugnis -- der Hinweis bricht ab"
fi

# ------------------------------------------- 1b. importierte Unit: kein Hinweis + 3
mkdir -p "$TMP/u/upack"
cat > "$TMP/u/upack/mod.lyx" <<'LYX'
pub fn StrLen(s: pchar): int64 { return 42; }
LYX
cat > "$TMP/u/haupt.lyx" <<'LYX'
import upack.mod;
fn main(): int64 { PrintLn(StrLen("abc"c)); return 0; }
LYX
rm -f "$TMP/u/haupt.bin"
MELD2="$(cd "$TMP/u" && "$LYXC" haupt.lyx -o haupt.bin --std-path="$ROOT" -I. 2>&1)"
case "$MELD2" in
  *"verdeckt das Builtin"*) no "#2948 importierte Unit schweigt" "Hinweis kommt, obwohl dort nichts verdeckt wird" ;;
  *) ok "#2948 importierte Unit schweigt" ;;
esac
if [ -x "$TMP/u/haupt.bin" ]; then
  W2="$(cd "$TMP/u" && ./haupt.bin 2>&1)"
  if [ "$W2" = "3" ]; then ok "#2948 Asymmetrie belegt: importiert liefert 3 (Builtin)"
  else no "#2948 Asymmetrie" "erwartet 3 (Builtin), bekommen '$W2' -- stimmt die Festlegung aus docs/ebnf.md 15.4 noch?"; fi
else
  no "#2948 Asymmetrie" "die importierte Fassung uebersetzt nicht"
fi

# ------------------------------------------- 1c. ohne Rumpf kein Hinweis
# `extern fn` verdeckt nichts -- die Verdeckung haengt am RUMPF (docs/ebnf.md 15.4).
cat > "$TMP/ohnerumpf.lyx" <<'LYX'
extern "c" fn StrLen(s: pchar): int64;
fn main(): int64 { return 0; }
LYX
MELD3="$("$LYXC" "$TMP/ohnerumpf.lyx" -o "$TMP/or.bin" --std-path=. 2>&1)"
case "$MELD3" in
  *"verdeckt das Builtin"*) no "#2948 Deklaration ohne Rumpf schweigt" "Hinweis kommt trotzdem" ;;
  *) ok "#2948 Deklaration ohne Rumpf schweigt" ;;
esac

# ------------------------------------------- 1d. gewoehnlicher Name schweigt
cat > "$TMP/normal.lyx" <<'LYX'
fn MeineLaenge(s: pchar): int64 { return 42; }
fn main(): int64 { PrintLn(MeineLaenge("abc"c)); return 0; }
LYX
MELD4="$("$LYXC" "$TMP/normal.lyx" -o "$TMP/n.bin" --std-path=. 2>&1)"
case "$MELD4" in
  *"verdeckt das Builtin"*) no "#2948 Name ohne Builtin schweigt" "Hinweis kommt bei einem freien Namen" ;;
  *) ok "#2948 Name ohne Builtin schweigt" ;;
esac

# ------------------------------------------- 2. widersprechende Ausgabeschalter
cat > "$TMP/leer.lyx" <<'LYX'
fn main(): int64 { return 0; }
LYX
rm -f "$TMP/pe.bin"
MW="$("$LYXC" "$TMP/leer.lyx" --target=linux --format=pe -o "$TMP/pe.bin" --std-path=. 2>&1)"
case "$MW" in
  *"widerspricht --target=linux"*) ok "#2948 --format=pe gegen --target=linux wird benannt" ;;
  *) no "#2948 --format=pe gegen --target=linux" "kein Widerspruch gemeldet: $MW" ;;
esac
case "$MW" in
  *"gemeint ist vermutlich --target=win64"*) ok "#2948 Meldung nennt, was gemeint sein duerfte" ;;
  *) no "#2948 Meldung nennt den Vorschlag" "fehlt" ;;
esac
# Die WIRKUNG: kein PE32+ hinter dem Ruecken des Nutzers.
if [ ! -e "$TMP/pe.bin" ]; then ok "#2948 kein Erzeugnis bei Widerspruch"
else no "#2948 kein Erzeugnis bei Widerspruch" "es entstand: $(file -b "$TMP/pe.bin" | cut -c1-60)"; fi

# Die Meldung muss VOR der Folgewirkung kommen: kein Wort von Syscalls (#2519).
case "$MW" in
  *"rohe Linux-Syscalls"*) no "#2948 Widerspruch kommt vor der Folgewirkung" "es meldet die Folgewirkung aus #2519" ;;
  *) ok "#2948 Widerspruch kommt vor der Folgewirkung" ;;
esac

# Gegenseite 1: win64 + pe passt zusammen und muss durchlaufen.
rm -f "$TMP/w64.bin"
"$LYXC" "$TMP/leer.lyx" --target=win64 --format=pe -o "$TMP/w64.bin" --std-path=. >/dev/null 2>&1
if [ -e "$TMP/w64.bin" ]; then ok "#2948 --target=win64 --format=pe laeuft weiter"
else no "#2948 --target=win64 --format=pe" "wird abgewiesen -- die Pruefung greift zu weit"; fi

# Gegenseite 2: `x86_64` nennt nur eine ARCHITEKTUR, kein Betriebssystem --
# dort darf --format das Ziel weiter waehlen (das ist #1526 und bleibt).
rm -f "$TMP/arch.bin"
"$LYXC" "$TMP/leer.lyx" --target=x86_64 --format=pe -o "$TMP/arch.bin" --std-path=. >/dev/null 2>&1
if [ -e "$TMP/arch.bin" ]; then ok "#2948 --target=x86_64 --format=pe bleibt erlaubt (nur Architektur)"
else no "#2948 --target=x86_64 --format=pe" "abgewiesen -- die Pruefung unterscheidet Arch und OS nicht"; fi

# Gegenseite 3: linux + elf ist kein Widerspruch.
rm -f "$TMP/elf.bin"
"$LYXC" "$TMP/leer.lyx" --target=linux --format=elf -o "$TMP/elf.bin" --std-path=. >/dev/null 2>&1
if [ -e "$TMP/elf.bin" ]; then ok "#2948 --target=linux --format=elf laeuft weiter"
else no "#2948 --target=linux --format=elf" "wird abgewiesen"; fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
