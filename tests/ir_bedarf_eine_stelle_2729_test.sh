#!/usr/bin/env bash
# #2729: Die Bedarfsbuchfuehrung von ir_lower hat EINE Stelle je Puffer.
#
# Der Defekt aus #2709 war eine zweite, nicht nachgezogene Buchungsstelle:
# `_findFuncByName` markierte "wird gebraucht" nur unterhalb von wantCap,
# oberhalb fiel die Markierung STILL aus -- der Rumpf entstand nie, der Aufruf
# lief in eine leere Funktion. Ein Waechter am Grenzfall selbst liess sich
# nicht bauen: acht Versuche (fuenf im Issue, Weg 2 am Erzeugnis, Anfangswert
# 64) waren auch mit dem kaputten Compiler GRUEN, weil der wachsende Zweig die
# Kapazitaet vorher selbst hebt. Darum bewacht dieser Test nicht den
# Grenzfall, sondern die Form, die ihn moeglich machte: dass es neben der
# Hilfsfunktion noch eine zweite Stelle gibt, die den Puffer anfasst.
#
# Dazu drei Wirkungspruefungen: der Bedarf muss ueber die Anfangskapazitaet
# hinaus greifen (1200 gerufene freie Funktionen), er muss das fuer Methoden
# und fuer verschachtelte Funktionen genauso tun -- in allen drei Faellen
# gemessen am WERT, nicht am Uebersetzen.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
PASS=0; FAIL=0
ok()   { echo "PASS $1"; PASS=$((PASS+1)); }
nok()  { echo "FAIL $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

Q="src/ir_lower.lyx"

# ---------------------------------------------------------------- Form
# Jeder Zugriff auf wantBuf/wantCap/doneBuf/doneCap gehoert in eine der vier
# Hilfsfunktionen oder in init (Anlegen und Nullen). Zeilen ausserhalb sind
# die zweite Stelle, die #2709 war.
ZUG="$(grep -n 'self\.wantBuf\|self\.doneBuf' "$Q" | cut -d: -f1)"
AUSSERHALB=""
for z in $ZUG; do
  # Name der umgebenden Funktion: letzte "fn ..."-Zeile vor z
  FN="$(awk -v z="$z" 'NR<=z && /^  (pub )?fn /{ sub(/^  (pub )?fn /,""); sub(/\(.*/,""); n=$0 } END{ print n }' "$Q")"
  case "$FN" in
    _wantMarkieren|_wantGewollt|_doneMarkieren|_doneSchon|init) ;;
    *) AUSSERHALB="$AUSSERHALB $z($FN)" ;;
  esac
done
if [ -z "$AUSSERHALB" ]; then
  ok "wantBuf/doneBuf werden nur in _wantMarkieren/_wantGewollt/_doneMarkieren/_doneSchon/init angefasst"
else
  nok "zweite Buchungsstelle in $Q:$AUSSERHALB -- #2709 war genau das; die Hilfsfunktionen benutzen"
fi

# Die vier Funktionen muessen da sein, und die beiden Markierer muessen
# WACHSEN (eine Fassung ohne alloc waere die stille Verwerfung von #2709).
for f in _wantMarkieren _wantGewollt _doneMarkieren _doneSchon; do
  if grep -q "^  fn $f(" "$Q"; then ok "$f vorhanden"; else nok "$f fehlt in $Q"; fi
done
for f in _wantMarkieren _doneMarkieren; do
  RUMPF="$(awk -v f="  fn $f(" 'index($0,f)==1{an=1} an{print} an && /^  }$/{exit}' "$Q")"
  if printf '%s' "$RUMPF" | grep -q 'alloc('; then
    ok "$f laesst den Puffer wachsen (alloc im Rumpf)"
  else
    nok "$f waechst nicht -- oberhalb der Kapazitaet faellt die Buchung still aus (#2709)"
  fi
  if printf '%s' "$RUMPF" | grep -q 'if i < 0 { return; }'; then
    ok "$f verwirft nur den unbekannten Index (-1)"
  else
    nok "$f prueft den unbekannten Index nicht"
  fi
done

# init nullt je Puffer mit SEINER Grenze (#3087).
if grep -q 'while wbI < self.wantCap { poke8(self.wantBuf + wbI, 0); poke8(self.doneBuf + wbI, 0)' "$Q"; then
  nok "init nullt doneBuf mit der Grenze von wantBuf (#3087) -- je Puffer eine Schleife"
else
  ok "init nullt jeden Puffer mit seiner eigenen Grenze (#3087)"
fi

# ------------------------------------------------------------- Wirkung
# 1200 freie Funktionen, alle gerufen: der Bedarf muss ueber die
# Anfangskapazitaet (1024) hinaus gebucht werden. Faellt eine Buchung aus,
# fehlt ein Rumpf und die Summe stimmt nicht.
{
  echo 'import std.io;'
  for i in $(seq 1 1200); do echo "fn pb$i(x: int64): int64 { return x * 2 + $i; }"; done
  echo 'fn main(): int64 {'
  echo '  var s: int64 := 0;'
  for i in $(seq 1 1200); do echo "  s := s + pb$i(1);"; done
  echo '  PrintLn("s=" + IntToStr(s));'
  echo '  return 0;'
  echo '}'
} > "$TMP/frei.lyx"
# erwartet: Summe aus 1200 * 2 + (1+..+1200)
ERW=$(( 1200 * 2 + 1200 * 1201 / 2 ))
if "$LYXC" --std-path=. "$TMP/frei.lyx" -o "$TMP/frei" >"$TMP/frei.log" 2>&1; then
  AUS="$("$TMP/frei" 2>&1)"
  if [ "$AUS" = "s=$ERW" ]; then
    ok "1200 gerufene freie Funktionen: s=$ERW (Bedarf ueber die Anfangskapazitaet hinaus gebucht)"
  else
    nok "1200 freie Funktionen: '$AUS' erwartet 's=$ERW' -- ein Rumpf fehlt (#2709)"
  fi
else
  nok "1200 freie Funktionen uebersetzen nicht: $(tail -2 "$TMP/frei.log")"
fi

# 300 Klassen, jede Methode gerufen: dieselbe Frage fuer die Methodenbuchung,
# die #2063/#1783 betrifft.
{
  echo 'import std.io;'
  for i in $(seq 1 300); do
    echo "type TM$i = class { w: int64; fn Hol(): int64 { return $i; } }"
  done
  echo 'fn main(): int64 {'
  echo '  var m: int64 := 0;'
  for i in $(seq 1 300); do echo "  var o$i: TM$i := new TM$i(); m := m + o$i.Hol();"; done
  echo '  PrintLn("m=" + IntToStr(m));'
  echo '  return 0;'
  echo '}'
} > "$TMP/meth.lyx"
ERWM=$(( 300 * 301 / 2 ))
if "$LYXC" --std-path=. "$TMP/meth.lyx" -o "$TMP/meth" >"$TMP/meth.log" 2>&1; then
  AUSM="$("$TMP/meth" 2>&1)"
  if [ "$AUSM" = "m=$ERWM" ]; then
    ok "300 Klassen mit gerufener Methode: m=$ERWM"
  else
    nok "300 Methoden: '$AUSM' erwartet 'm=$ERWM' -- Methodenbuchung faellt aus"
  fi
else
  nok "300 Klassen uebersetzen nicht: $(tail -2 "$TMP/meth.log")"
fi

# Verschachtelte Funktionen: ihre Buchung "Rumpf erzeugt" stand bis #2729
# ebenfalls unter `nsIdx < self.doneCap` und fiel oberhalb still aus. Hier
# viele davon, damit die Indizes hoch liegen.
{
  echo 'import std.io;'
  for i in $(seq 1 200); do
    echo "fn huelle$i(x: int64): int64 {"
    echo "  fn innen$i(y: int64): int64 { return y + $i; }"
    echo "  return innen$i(x);"
    echo "}"
  done
  echo 'fn main(): int64 {'
  echo '  var n: int64 := 0;'
  for i in $(seq 1 200); do echo "  n := n + huelle$i(1);"; done
  echo '  PrintLn("n=" + IntToStr(n));'
  echo '  return 0;'
  echo '}'
} > "$TMP/nest.lyx"
ERWN=$(( 200 + 200 * 201 / 2 ))
if "$LYXC" --std-path=. "$TMP/nest.lyx" -o "$TMP/nest" >"$TMP/nest.log" 2>&1; then
  AUSN="$("$TMP/nest" 2>&1)"
  if [ "$AUSN" = "n=$ERWN" ]; then
    ok "200 verschachtelte Funktionen: n=$ERWN"
  else
    nok "200 verschachtelte Funktionen: '$AUSN' erwartet 'n=$ERWN' -- Buchung faellt aus (#2729)"
  fi
else
  nok "verschachtelte Funktionen uebersetzen nicht: $(tail -2 "$TMP/nest.log")"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
