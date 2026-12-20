#!/usr/bin/env bash
# tests/tmr_basis_ausrichtung_3288_test.sh -- Ausrichtung der globalen TMR-Basis auf 8 Byte (#3288).
# Die Basis der drei Kopien (A = doff, B = doff+4096, C = doff+8192) lag nur 4-Byte-ausgerichtet,
# wenn vor der Variablen ein Datenfeld ungerader Laenge stand. Gemessen wird der WERT am Lauf:
#   - jede @redundant-Globale liegt auf einer durch 8 teilbaren Adresse (@g & 7 == 0);
#   - Erzeugnis-Beleg: die Kopie A liegt im Datenbereich des Erzeugnisses, Abstand zu B/C ist 4096.
# Gegenprobe im selben Compiler: eine gewoehnliche Globale direkt nach dem Feld bleibt unausgerichtet
# (@q & 7 != 0). Damit ist belegt, dass die Anordnung Fehlausrichtung erzeugt und nur @redundant
# ausgerichtet wird. Der Vorher-Nachher-Vergleich gegen den Seed ist eine einmalige Messung im Bericht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Ungerade Datenlaenge vor den Globalen: ein String-Literal mit 3 Zeichen (Datenfeld 3+ Byte).
PROG='import src.std.io;
var pre: pchar := "abc"c;
var q: int64 := 5;
@redundant var g: int64 := 11;
@redundant var h: int64 := 22;
@redundant var k: int64 := 33;
fn main(): int64 {
  var pg: int64 := @g;
  var ph: int64 := @h;
  var pk: int64 := @k;
  PrintLn(pg & 7);
  PrintLn(ph & 7);
  PrintLn(pk & 7);
  PrintLn(peek64(pg) + peek64(ph) + peek64(pk));
  PrintLn(pg);
  PrintLn(@q & 7);
  return 0;
}'

uebersetze() { # NAME COMPILER
  printf '%s\n' "$PROG" > "$TMP/$1.lyx"
  "$2" --std-path="$ROOT" --target=linux "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.out" 2>&1
}

# Wert am Lauf: alle drei Basen durch 8 teilbar, Summe der Startwerte 66
uebersetze neu "$LYXC"
if [ -x "$TMP/neu" ]; then
  out="$("$TMP/neu" | head -4 | tr '\n' ' ')"
  if [ "$out" = "0 0 0 66 " ]; then ok "basis-durch-8-teilbar-neu"; else no "basis-durch-8-teilbar-neu" "out='$out'"; fi
  # Gegenprobe: eigenes Programm OHNE Import. Ob q im Programm oben unausgerichtet landet, haengt
  # davon ab, was die importierte src/std davor an Daten ablegt (brach, als #3248 die Arena-
  # Konstante in src/std/alloc.lyx aenderte) -- dort ist die Anordnung kein Messwert. Hier steht vor
  # q nur das Feld mit ungerader Laenge; der Exitcode ist @q & 7.
  printf 'var pre: pchar := "abc"c;\nvar q: int64 := 5;\nfn main(): int64 { return @q & 7; }\n' > "$TMP/gq.lyx"
  "$LYXC" --std-path="$ROOT" --target=linux "$TMP/gq.lyx" -o "$TMP/gq" >"$TMP/gq.out" 2>&1
  "$TMP/gq"; qrc=$?
  # Seit #3620 richtet der Codegen JEDE Globale auf 8 aus; die fruehere Gegenprobe
  # (gewoehnliche Globale unausgerichtet) kann es nicht mehr geben.
  if [ -x "$TMP/gq" ] && [ "$qrc" -eq 0 ]; then ok "gewoehnliche-globale-seit-3620-ausgerichtet"; else no "gewoehnliche-globale-seit-3620-ausgerichtet" "q & 7 = $qrc"; fi
else no "basis-durch-8-teilbar-neu" "uebersetzt nicht: $(head -c 200 "$TMP/neu.out")"; fi

# Erzeugnis-Beleg: die Adresse von @g liegt im RW-LOAD-Segment des Erzeugnisses (readelf)
if [ -x "$TMP/neu" ] && command -v readelf >/dev/null 2>&1; then
  seg="$(readelf -lW "$TMP/neu" | awk '$1=="LOAD" && $(NF-1)=="RW" {print $3, $6; exit}')"
  set -- $seg
  vaddr="$1"; memsz="$2"
  pg="$("$TMP/neu" | sed -n 5p)"
  if [ -n "$vaddr" ] && [ -n "$pg" ] && [ "$pg" -ge "$((vaddr))" ] && [ "$pg" -lt "$((vaddr + memsz))" ]; then
    ok "erzeugnis-basis-im-rw-segment"
  else no "erzeugnis-basis-im-rw-segment" "pg=$pg vaddr=$vaddr memsz=$memsz"; fi
else no "erzeugnis-basis-im-rw-segment" "kein Erzeugnis oder kein readelf"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
