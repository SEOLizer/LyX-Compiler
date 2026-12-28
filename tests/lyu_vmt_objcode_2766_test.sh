#!/bin/bash
# #2766  Gegen den ausgelieferten Vorkompilatbaum liess sich keine
#        LyxVision-Anwendung bauen: jede Init-Methode von TApplication brach
#        mit "liegt nur als .lyu vor, ihr Objektcode fehlt (#2014 Stufe 5)" ab,
#        obwohl tapplication.lyu ein brauchbares x86_64-Abbild mit genau diesen
#        Symbolen traegt.
#
#        Ursache war die REIHENFOLGE, gemessen mit Sonden an beiden Stellen:
#        die Methoden einer importierten Unit werden durchlaufen -- und fuer
#        jede virtuelle entsteht der Melde-Stub -- BEVOR cg_bindeAbbild das
#        Abbild derselben Unit einbindet. Zum Stub-Zeitpunkt gibt es die Marke
#        des Rumpfs also noch nicht; eine Pruefung "liegt der Code vor?" an der
#        Stub-Stelle kann nicht greifen.
#
#        Der Stub blieb damit im VMT-Platz der WIRTSklasse stehen. Objekte, die
#        eine Fabrikfunktion der Unit selbst erzeugt, tragen die VMT des
#        Abbilds und liefen richtig -- deshalb war der Fall so schwer zu
#        sehen. Wer die Klasse im Wirt mit `new` baut, bekam den Stub.
#
#        Dieser Test baut deshalb GENAU diese Form: Klasse erbt von einer
#        Basis in einer ANDEREN Unit, beide nur als .lyu, und `new` steht im
#        Wirt. Vor dem Fix: rc 1 mit der Meldung. Danach: der WERT 77.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
# Der Wirt wird aus einem Verzeichnis OHNE std/ gebaut, der Pfad muss also
# absolut sein. lyxc_guard.sh biegt LYXC auf einen Wrapper um -- deshalb hier
# zuerst den Absolutpfad bilden und DANN die Grenze einbinden (#1294).
LYXC="${LYXC:-./lyxc}"
case "$LYXC" in
  /*) ;;
  ./*) LYXC="$ROOT/${LYXC#./}" ;;
  *)  [ -x "$ROOT/$LYXC" ] && LYXC="$ROOT/$LYXC" ;;
esac
[ -f tests/lib/lyxc_guard.sh ] && . tests/lib/lyxc_guard.sh   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/bas.lyx" <<'LYX'
unit bas;
pub type TBas6 = class {
  w: int64;
  virtual fn Wer(): int64 { return 1; }
};
LYX
cat > "$T/abl.lyx" <<'LYX'
unit abl;
import bas;
pub type TAbl6 = class extends TBas6 {
  x: int64;
  override fn Wer(): int64 { return 77; }
};
LYX
# `new` im WIRT -- das ist der Fall, der die Wirts-VMT benutzt.
cat > "$T/wirt.lyx" <<'LYX'
import abl;
import std.io;
fn main(): int64 {
  var a: TAbl6 := new TAbl6();
  a.x := 0;
  Print("WER "); PrintInt(a.Wer()); PrintLn("");
  return 0;
}
LYX

baue() { # $1 = zusaetzliche Flags fuer die Units ("" = ohne Abbild)
  rm -rf "$T/nur"; mkdir -p "$T/nur"
  ( cd "$T" && "$LYXC" $1 -I. --compile-unit bas.lyx -o nur/bas.lyu ) >"$T/u1.log" 2>&1 || return 1
  ( cd "$T" && "$LYXC" $1 -I. --compile-unit abl.lyx -o nur/abl.lyu ) >"$T/u2.log" 2>&1 || return 1
  cp "$T/wirt.lyx" "$T/nur/wirt.lyx"
  # Gebaut wird IM Verzeichnis mit den .lyu und OHNE std/ darin: sonst
  # bevorzugt der Resolver die Quellen aus dem CWD und die Messung ist wertlos.
  ( cd "$T/nur" && "$LYXC" --std-path="$ROOT" -I. wirt.lyx -o wirt ) >"$T/w.log" 2>&1
  return $?
}

# ── 1) MIT Abbild: der Rumpf aus dem Abbild muss laufen
if baue "--with-objcode"; then
  pr ok "mit Abbild: der Wirt uebersetzt gegen die .lyu"
  ( ulimit -v 2000000; cd "$T/nur" && timeout 60 ./wirt ) > "$T/mit.out" 2>&1
  rc=$?
  wert=$(sed -n 's/^WER //p' "$T/mit.out" | tail -1)
  if [ "$rc" -eq 0 ] && [ "$wert" = "77" ]; then
    pr ok "mit Abbild: die Ueberschreibung laeuft und liefert 77"
  else
    pr no "mit Abbild: rc=$rc WER='$wert' (77 erwartet) -- $(grep -o 'lyxc:.*' "$T/mit.out" | head -1)"
  fi
  # Nicht nur "kein Absturz": die Meldung darf NICHT auftreten.
  if grep -q "liegt nur als .lyu vor" "$T/mit.out"; then
    pr no "mit Abbild: der Melde-Stub wurde trotzdem genommen"
  else
    pr ok "mit Abbild: der Melde-Stub wird nicht genommen"
  fi
else
  pr no "mit Abbild: Bau scheitert -- $(grep -iE 'error' "$T/u1.log" "$T/u2.log" "$T/w.log" 2>/dev/null | head -1)"
fi

# ── 2) OHNE Abbild: der Waechter muss LAUT bleiben
#
# Die Gegenprobe ist der Kern: ein Fix, der den Stub generell weglaesst, waere
# von Pruefung 1 allein erfuellt -- und wuerde aus einer erkannten Luecke einen
# Sprung nach 0 machen. Ohne Abbild MUSS die Meldung kommen.
if baue "--without-objcode"; then
  ( ulimit -v 2000000; cd "$T/nur" && timeout 60 ./wirt ) > "$T/ohne.out" 2>&1
  rc2=$?
  if [ "$rc2" -ne 0 ] && grep -q "liegt nur als .lyu vor" "$T/ohne.out"; then
    pr ok "ohne Abbild: Abbruch mit der Meldung aus #2014 Stufe 5 (rc=$rc2)"
  elif [ "$rc2" -eq 0 ]; then
    pr no "ohne Abbild: laeuft durch, obwohl kein Objektcode vorliegt -- stille Fehlfunktion"
  else
    pr no "ohne Abbild: rc=$rc2, aber ohne die Meldung: $(head -c 120 "$T/ohne.out" | tr -d '\n')"
  fi
  if grep -q "TAbl6.Wer" "$T/ohne.out"; then
    pr ok "ohne Abbild: die Meldung nennt Klasse und Methode"
  else
    pr no "ohne Abbild: die Meldung nennt die Namen nicht"
  fi
else
  pr no "ohne Abbild: Bau scheitert -- $(grep -iE 'error' "$T/w.log" 2>/dev/null | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Rumpf aus dem Abbild wird benutzt, ohne Abbild bleibt der Waechter laut (#2766)"
