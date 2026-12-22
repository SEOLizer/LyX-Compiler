#!/usr/bin/env bash
# tests/speicherregionen_2908_test.sh -- Speicherregionen und `move x to g;` (#2908, LF-01, LF-03).
# Geprueft wird die WIRKUNG am Erzeugnis, beide Seiten:
#   (ro-Region: dort liegt keine Variable; `let` gibt es auf Modulebene nicht)
#   - Ablage: Adresse & 0xFFF der Variablen = von Hand gerechneter Offset in der Region
#     (g: 0, t: 8 -- die TMR-Variable belegt danach 8200 Byte --, h in der Region KLEIN: 0);
#     eine Variable ohne `region` liegt AUSSERHALB der Region (Abstand zur Regionsbasis);
#   - Wert nach dem move; bei @redundant stehen alle drei Zellen (Zellen per peek64 gelesen)
#     und eine verfaelschte Kopie wird ueberstimmt;
#   - Kopierpruefung: ohne Testhook 0 Abweichungen, mit --move-fault genau die erwarteten
#     (2: eine Zelle ohne TMR, Kopie B mit TMR); mit `fault hard` Exit 132, ohne Hook Exit 0;
#   - Quelle nach move ungueltig; jede unzulaessige Form wird laut abgewiesen -- und die
#     zulaessige Gegenform uebersetzt (beide Seiten);
#   - Altcode: `move` als Funktions- und Variablenname bleibt gueltig;
#   - IR-Ziel (arm64) weist laut ab.
# NICHT abgedeckt (Rest, siehe docs/speicherregionen-2908.md): Handler statt Zaehler,
# feste Hardware-Adressen (base=) auf Bare-Metal-Zielen, IR-Weg, Quelle global/in Zweigen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

printf 'region SRAM size=32768\nregion ROM size=4096 ro\nregion KLEIN size=64\n' > "$TMP/p.txt"
printf 'region SRAM size=32768\nregion ROM size=4096 ro\nregion KLEIN size=64\nfault hard\n' > "$TMP/ph.txt"

# bau NAME PROFIL SCHALTER QUELLE -> $TMP/NAME (Erzeugnis) oder Misserfolg
bau() {
  printf '%s\n' "$4" > "$TMP/$1.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$2" ] && args+=(--speicherprofil="$TMP/$2")
  [ -n "$3" ] && args+=($3)
  "$LYXC" "${args[@]}" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.err" 2>&1
}
# lauf NAME PROFIL SCHALTER QUELLE ERWARTET
lauf() {
  if ! bau "$1" "$2" "$3" "$4"; then no "$1" "uebersetzt nicht: $(grep -h error "$TMP/$1.err" | head -1)"; return; fi
  got="$("$TMP/$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$5 " ]; then ok "$1"; else no "$1" "got='$got' want='$5'"; fi
}
# nein NAME PROFIL QUELLE MELDUNG: muss abbrechen, mit der Meldung, ohne Erzeugnis
nein() {
  rm -f "$TMP/$1"
  if bau "$1" "$2" "" "$3"; then no "$1" "ohne Fehler"; return; fi
  if [ -e "$TMP/$1" ]; then no "$1" "Erzeugnis trotz Fehler"; return; fi
  grep -q -- "$4" "$TMP/$1.err" && ok "$1" || no "$1" "keine Meldung '$4': $(grep -h error "$TMP/$1.err" | head -1)"
}

Q_BASIS='import src.std.io;
var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;
var h: int64 region KLEIN := 3;
var normal: int64 := 4;
fn setze(w: int64): int64 {
  move w to g;
  return 0;
}
fn main(): int64 {
  var x: int64 := 42;
  move x to g;
  var y: int64 := 77;
  move y to t;
  PrintLn(g);
  PrintLn(t);
  PrintLn(h);
  PrintLn(@g & 4095);
  PrintLn(@t & 4095);
  PrintLn(@h & 4095);
  PrintLn(@t - @g);
  PrintLn((@normal - @g) < 0 || (@normal - @g) >= 32768);
  PrintLn(peek64(@t) == 77 && peek64(@t + 4096) == 77 && peek64(@t + 8192) == 77);
  PrintLn(MoveFehler());
  setze(5);
  PrintLn(g);
  return 0;
}'
# 42 77 3 | Offsets 0 8 0 | Abstand 8 | normal ausserhalb 1 | drei Zellen 1 | 0 Abweichungen | Parameter 5
lauf region.wert-und-ablage p.txt "" "$Q_BASIS" "42 77 3 0 8 0 8 true true 0 5"

# TMR in der Region: eine verfaelschte Kopie wird beim Lesen ueberstimmt (Stimme 2 aus 3).
lauf region.tmr-stimmt p.txt "" 'import src.std.io;
@redundant var t: int64 region SRAM := 2;
fn main(): int64 {
  var y: int64 := 77;
  move y to t;
  poke64(@t + 4096, 5);
  PrintLn(t);
  PrintLn(is_tmr(t));
  return 0;
}' "77 1"

# Kopierpruefung, beide Seiten: ohne Hook 0, mit Hook genau 2 (g: die einzige Zelle, t: Kopie B).
Q_HOOK='import src.std.io;
var g: int64 region SRAM := 1;
@redundant var t: int64 region SRAM := 2;
fn main(): int64 {
  var x: int64 := 42;
  move x to g;
  var y: int64 := 77;
  move y to t;
  PrintLn(MoveFehler());
  PrintLn(g);
  PrintLn(t);
  return 0;
}'
lauf pruefung.ohne-hook-null p.txt "" "$Q_HOOK" "0 42 77"
lauf pruefung.hook-zaehlt p.txt "--move-fault" "$Q_HOOK" "2 43 77"

# fault hard: mit Hook Trap (SIGILL = 132), ohne Hook normales Ende.
if bau hart.ja ph.txt "--move-fault" "$Q_HOOK"; then
  ( ulimit -c 0; "$TMP/hart.ja" >/dev/null 2>&1 ) 2>/dev/null; rc=$?
  [ "$rc" = 132 ] && ok "pruefung.hart-trap" || no "pruefung.hart-trap" "rc=$rc want 132"
else no "pruefung.hart-trap" "uebersetzt nicht"; fi
if bau hart.nein ph.txt "" "$Q_HOOK"; then
  "$TMP/hart.nein" >/dev/null 2>&1; rc=$?
  [ "$rc" = 0 ] && ok "pruefung.hart-ohne-hook-ruhig" || no "pruefung.hart-ohne-hook-ruhig" "rc=$rc want 0"
else no "pruefung.hart-ohne-hook-ruhig" "uebersetzt nicht"; fi

# Altcode: `move` bleibt als Name gueltig (weiches Wort).
lauf altcode.move-als-name "" "" 'import src.std.io;
fn move(a: int64): int64 { return a + 1; }
fn main(): int64 {
  var to2: int64 := move(3);
  PrintLn(to2);
  return 0;
}' "4"

# Ablehnungen (Gegenform steht oben bzw. unten: dieselbe Quelle ohne den Fehler uebersetzt).
nein abw.ro-region p.txt 'var r: int64 region ROM := 1;
fn main(): int64 { return 0; }' "schreibgeschuetzt (ro)"
nein abw.region-voll p.txt 'var r: int64 region KLEIN := 1; @redundant var s: int64 region KLEIN := 2;
fn main(): int64 { return 0; }' "kein Platz"
lauf abw.region-passt p.txt "" 'import src.std.io;
var a1: int64 region KLEIN := 1; var a2: int64 region KLEIN := 2;
fn main(): int64 { PrintLn(a1 + a2); return 0; }' "3"
nein abw.unbekannte-region p.txt 'var r: int64 region NIRGENDS := 1;
fn main(): int64 { return 0; }' "unbekannte Region"
nein abw.ohne-profil "" 'var r: int64 region SRAM := 1;
fn main(): int64 { return 0; }' "ohne Zielprofil"
nein abw.array p.txt 'var r: [4]int64 region SRAM;
fn main(): int64 { return 0; }' "nur ganzzahlige Typen"
nein abw.lokale-region p.txt 'fn main(): int64 { var x: int64 region SRAM := 1; return 0; }' "nur an Modulvariablen"
nein abw.quelle-nach-move p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return x; }' "nach dem move ungueltig"
nein abw.quelle-zuweisung-nach-move p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; x := 2; return 0; }' "nach dem move ungueltig"
lauf abw.quelle-vorher-benutzt p.txt "" 'import src.std.io;
var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 5; PrintLn(x + 1); move x to g; PrintLn(g); return 0; }' "6 5"
nein abw.move-im-zweig p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; if (x == 1) { move x to g; } return 0; }' "oberster Ebene"
nein abw.ziel-ohne-region p.txt 'var g: int64 := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return 0; }' 'mit .region NAME.'
nein abw.typ-verschieden p.txt 'var g: int32 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; move x to g; return 0; }' "denselben ausdruecklich"
nein abw.adresse-der-quelle p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var x: int64 := 1; var p: int64 := @x; move x to g; return 0; }' "mit @ angesprochen"
nein abw.quelle-global p.txt 'var g: int64 region SRAM := 1; var q: int64 := 2;
fn main(): int64 { move q to g; return 0; }' "Parameter oder eine lokale"
nein abw.ziel-verdeckt p.txt 'var g: int64 region SRAM := 1;
fn main(): int64 { var g: int64 := 0; var x: int64 := 1; move x to g; return 0; }' "verdeckt"

# Profil: jede Fehlform laut.
profil_nein() {
  printf '%s\n' "$2" > "$TMP/bad.txt"
  printf 'fn main(): int64 { return 0; }\n' > "$TMP/pn.lyx"
  if "$LYXC" --std-path="$ROOT" --target=linux --speicherprofil="$TMP/bad.txt" "$TMP/pn.lyx" -o "$TMP/pn" >"$TMP/pn.err" 2>&1; then no "$1" "ohne Fehler"; return; fi
  grep -q -- "$3" "$TMP/pn.err" && ok "$1" || no "$1" "keine Meldung '$3': $(grep -h error "$TMP/pn.err" | head -1)"
}
profil_nein profil.unbekannte-anweisung 'region A size=8
bank B size=8' "unbekannte Anweisung"
profil_nein profil.name-doppelt 'region A size=8
region A size=16' "Name doppelt"
profil_nein profil.size-fehlt 'region A' "region: erwartet"
profil_nein profil.size-null 'region A size=0' "size muss"
profil_nein profil.fault-unbekannt 'fault weich' 'nur .flag. oder .hard.'
# Profil nicht vorhanden: laut.
printf 'fn main(): int64 { return 0; }\n' > "$TMP/pn2.lyx"
if "$LYXC" --std-path="$ROOT" --target=linux --speicherprofil="$TMP/gibt-es-nicht.txt" "$TMP/pn2.lyx" -o "$TMP/pn2" >"$TMP/pn2.err" 2>&1; then no profil.nicht-lesbar "ohne Fehler"
else grep -q "nicht lesbar" "$TMP/pn2.err" && ok profil.nicht-lesbar || no profil.nicht-lesbar "keine Meldung"; fi

# IR-Ziel: laut abgewiesen (kein stilles Verwerfen von `region`).
printf 'var g: int64 region SRAM := 1;\nfn main(): int64 { return g; }\n' > "$TMP/ir.lyx"
if "$LYXC" --std-path="$ROOT" --target=linux-arm64 --speicherprofil="$TMP/p.txt" "$TMP/ir.lyx" -o "$TMP/ir" >"$TMP/ir.err" 2>&1; then no ir.arm64-abgewiesen "ohne Fehler"
else grep -q "nur --target=linux (x86-64)" "$TMP/ir.err" && ok ir.arm64-abgewiesen || no ir.arm64-abgewiesen "keine Meldung"; fi

echo "speicherregionen_2908: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
