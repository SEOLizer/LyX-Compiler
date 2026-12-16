#!/usr/bin/env bash
# tests/tmr_upgrade_2909_test.sh -- Nachtraegliches Upgrade einer lokalen Variablen zu
# @redundant mit tmr_upgrade(x) (#2909, LF-01/LF-02/LF-05). Geprueft wird die WIRKUNG:
#   - Wert vor und nach dem Upgrade bleibt gleich; danach ist x TMR (is_tmr 1);
#   - Lesezugriffe VOR dem Upgrade gehen nicht ueber den Voter (0 gevotete), danach je
#     Lesezugriff einer (--verify-tmr zaehlt sie, die Zahl ist von Hand nachgerechnet);
#   - mit --tmr-pruefbits derselbe Wert;
#   - jede nicht zugelassene Form wird laut abgelehnt: Schleife, Zweig, @x auf die
#     Variable, zweites Upgrade, globale Variable, Verschachtelung, IR-Ziel.
# NICHT abgedeckt (Folge): Upgrade globaler Variablen; Pruefung ungeschuetzter Rueckgaben
# und Uebergaben (LF-05 Typattribut, Abnahme 3 des Issues).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME SCHALTER QUELLE ERWARTET
lauf() {
  printf '%s\n' "$3" > "$TMP/c.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$2" ] && args+=($2)
  if ! "$LYXC" "${args[@]}" "$TMP/c.lyx" -o "$TMP/c.$1" >"$TMP/c.$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(grep -h error "$TMP/c.$1.err" | head -1)"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$4 " ]; then ok "$1"; else no "$1" "got='$got' want='$5'"; fi
}

# gevotet NAME QUELLE ERWARTET: Zahl der gevoteten Lesezugriffe laut --verify-tmr
gevotet() {
  printf '%s\n' "$2" > "$TMP/v.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target=linux --verify-tmr "$TMP/v.lyx" -o "$TMP/v.$1" >"$TMP/v.$1.err" 2>&1; then no "$1" "uebersetzt nicht"; return; fi
  n="$(grep -h '^TMR:' "$TMP/v.$1.err" | sed -E 's/.*, ([0-9]+) gevotete.*/\1/')"
  if [ "$n" = "$3" ]; then ok "$1"; else no "$1" "gevotete=$n want=$3"; fi
}

# nein NAME SCHALTER QUELLE MELDUNG: muss abbrechen, kein Erzeugnis, mit der Meldung
nein() {
  printf '%s\n' "$3" > "$TMP/n.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ "$1" = arm64 ] && args=(--std-path="$ROOT" --target=linux-arm64)
  [ -n "$2" ] && args+=($2)
  if "$LYXC" "${args[@]}" "$TMP/n.lyx" -o "$TMP/n.bin" >/dev/null 2>"$TMP/n.err"; then no "$1" "ohne Fehler"; return; fi
  grep -q "$4" "$TMP/n.err" && ok "$1" || no "$1" "keine Meldung '$4'"
}

Q_BASIS='import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  tmr_upgrade(x);
  PrintLn(is_tmr(x));
  PrintLn(x + 0);   // Ausdruck statt blossem Namen: der blosse Name waere ungeschuetzte Weitergabe (#2909 Abnahme 3)
  x := 9;
  PrintLn(x + 0);   // Ausdruck statt blossem Namen: der blosse Name waere ungeschuetzte Weitergabe (#2909 Abnahme 3)
  PrintLn(x + 1);
  return 0;
}'
lauf upgrade-wert-und-tmr "" "$Q_BASIS" "1 7 9 10"
lauf upgrade-wert-pruefbits "--tmr-pruefbits" "$Q_BASIS" "1 7 9 10"

# Vor dem Upgrade ungeschuetzt (0 gevotete), danach je Lesezugriff einer.
gevotet vor-upgrade-ungeschuetzt 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  PrintLn(x + 0);   // Ausdruck statt blossem Namen: der blosse Name waere ungeschuetzte Weitergabe (#2909 Abnahme 3)
  PrintLn(x + 0);   // Ausdruck statt blossem Namen: der blosse Name waere ungeschuetzte Weitergabe (#2909 Abnahme 3)
  tmr_upgrade(x);
  return 0;
}' 0
gevotet nach-upgrade-je-lesen-einer 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  tmr_upgrade(x);
  PrintLn(x + 0);   // Ausdruck statt blossem Namen: der blosse Name waere ungeschuetzte Weitergabe (#2909 Abnahme 3)
  PrintLn(x + 0);   // Ausdruck statt blossem Namen: der blosse Name waere ungeschuetzte Weitergabe (#2909 Abnahme 3)
  return 0;
}' 2

nein schleife "" 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  var i: int64 := 0;
  while (i < 2) { tmr_upgrade(x); i += 1; }
  return 0;
}' "oberster Ebene"
nein zweig "" 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  if (x > 1) { tmr_upgrade(x); }
  return 0;
}' "oberster Ebene"
nein adresse-von "" 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  var p: int64 := @x;
  tmr_upgrade(x);
  return 0;
}' "@x"
nein zweites-upgrade "" 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  tmr_upgrade(x);
  tmr_upgrade(x);
  return 0;
}' "skalare lokale"
nein global "" 'import src.std.io;
var g: int64 := 3;
fn main(): int64 {
  tmr_upgrade(g);
  return 0;
}' "keine lokale Variable"
nein verschachtelt "" 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  fn inner(): int64 { return 1; }
  tmr_upgrade(x);
  return 0;
}' "einfache Funktion"
nein arm64 "" 'import src.std.io;
fn main(): int64 {
  var x: int64 := 7;
  tmr_upgrade(x);
  return 0;
}' "arm64"

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
