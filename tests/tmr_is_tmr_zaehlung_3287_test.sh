#!/usr/bin/env bash
# tests/tmr_is_tmr_zaehlung_3287_test.sh -- #3287 Repro 3: is_tmr(x) und tmr_upgrade(x) meinen
# die Variable als GANZES. Der allgemeine Argumentweg von cg_genCall wertete x trotzdem aus
# (toter Voter-Lesezugriff), und --verify-tmr zaehlte ihn als gestimmten Lesezugriff.
# Gemessen wird die Bilanzzeile "TMR: ... N gevotete(r) Lesezugriff(e)": is_tmr darf nichts
# beitragen (Seite 1), ein echter Lesezugriff muss weiter genau 1 zaehlen (Seite 2, sonst
# waere ein Zaehler, der nie zaehlt, gruen).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# zaehl NAME QUELLE ERWARTETE_LESEZUGRIFFE [ERWARTETE_AUSGABE]
zaehl() {
  printf '%s\n' "$2" > "$TMP/c.lyx"
  "$LYXC" --std-path="$ROOT" --verify-tmr "$TMP/c.lyx" -o "$TMP/c" > "$TMP/o.txt" 2>&1
  got="$(grep '^TMR:' "$TMP/o.txt" | sed 's/.*Variable(n), \([0-9]*\) gevotete.*/\1/')"
  if [ "$got" != "$3" ]; then no "$1" "Lesezugriffe=$got erwartet=$3"; return; fi
  if [ -n "$4" ]; then
    run="$("$TMP/c" 2>&1 | tr '\n' ' ')"
    [ "$run" = "$4 " ] && ok "$1" || no "$1" "Ausgabe='$run' erwartet='$4'"
  else ok "$1"; fi
}

zaehl is_tmr-lokal 'fn main(): int64 { @redundant var k: int64 := 5; var a: int64 := is_tmr(k); return a - 1; }' 0
zaehl is_tmr-global '@redundant var g: int64 := 5; fn main(): int64 { var a: int64 := is_tmr(g); return a - 1; }' 0
zaehl is_tmr-anweisung 'fn main(): int64 { @redundant var k: int64 := 5; is_tmr(k); return 0; }' 0
zaehl is_tmr-plain 'import src.std.io; fn main(): int64 { var p: int64 := 3; PrintLn(is_tmr(p)); return 0; }' 0 "0"
# Gegenseite: ein echter Lesezugriff zaehlt weiter genau einmal, auch neben is_tmr
zaehl lesen-allein 'fn main(): int64 { @redundant var k: int64 := 5; var a: int64 := k; return a - 5; }' 1
zaehl lesen-neben-is_tmr 'import src.std.io; fn main(): int64 { @redundant var k: int64 := 5; var a: int64 := k; PrintLn(is_tmr(k)); return a - 5; }' 1 "1"
zaehl zwei-lesen-und-is_tmr 'fn main(): int64 { @redundant var k: int64 := 5; var a: int64 := k + k; var b: int64 := is_tmr(k); return a - 9 + b; }' 2
# tmr_upgrade auf schon redundanter Variable: kein Lesezugriff durch das Argument
zaehl upgrade-wirkt 'import src.std.io; fn main(): int64 { var k: int64 := 7; tmr_upgrade(k); PrintLn(is_tmr(k)); var c: int64 := k; PrintLn(c); return 0; }' 1 "1 7"

# Verdeckung: eine innere Funktion namens is_tmr gewinnt weiter gegen das Builtin (#2044)
printf 'import src.std.io; fn main(): int64 { fn is_tmr(x: int64): int64 { return 42; } PrintLn(is_tmr(3)); return 0; }\n' > "$TMP/n.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n" >/dev/null 2>&1 && [ "$("$TMP/n")" = "42" ]; then ok verdeckung-innere-funktion; else no verdeckung-innere-funktion "nicht 42"; fi

# #3287 Punkt 2 (Rueckweg ueber einen Zeiger): hinfaellig, weil JEDES @x auf die Variable in der
# Funktion das Upgrade laut abweist -- vor wie nach dem Aufruf. Der Test haelt die Ablehnung fest.
for v in 'var x: int64 := 7; tmr_upgrade(x); var p: int64 := @x; poke64(p, 9); return x;' \
         'var x: int64 := 7; var p: int64 := @x; poke64(p, 9); tmr_upgrade(x); return x;'; do
  printf 'fn main(): int64 { %s }\n' "$v" > "$TMP/a.lyx"
  if "$LYXC" --std-path="$ROOT" "$TMP/a.lyx" -o "$TMP/a" >/dev/null 2>"$TMP/a.err"; then no adresse-abgewiesen "uebersetzt ohne Fehler"
  elif grep -q "mit @x angesprochen" "$TMP/a.err"; then ok adresse-abgewiesen; else no adresse-abgewiesen "andere Meldung"; fi
done

echo "$PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
