#!/usr/bin/env bash
# tests/std_unit_abdeckung_test.sh — #2960.
#
# Die vorhandenen Waechter fragen "laeuft jeder Test?":
# tests/test_coverage_test.sh prueft, dass jedes TESTVERZEICHNIS von einem
# Runner gefahren wird, tests/ci_ziele_test.sh, dass jedes Make-Testziel in der
# CI steht. Die Gegenfrage fehlte: "hat jede UNIT einen Test?" -- und sie fand
# elf std-Units mit zusammen 180 exportierten Funktionen ohne eine einzige
# Testreferenz (8,3 % der Units). Dass das nicht theoretisch ist, zeigte der
# erste Griff in die groesste davon: SigmoidF64 in std/ml.lyx war nicht monoton.
#
# Erkannt wird eine Referenz als `std.<unit>` in tests/**. Grob, aber es ist
# genau die Erkennung, mit der die elf gefunden wurden, und sie ist eine
# UNTERGRENZE: eine Unit MIT Referenz kann schlecht geprueft sein, eine OHNE
# ist sicher ungeprueft.
#
# Ausnahmen stehen mit Grund in tests/std-ohne-test.txt. Bekommt eine Unit
# einen Test, muss ihr Eintrag verschwinden -- sonst wird dieses Ziel rot. Eine
# Liste, die nur waechst, ist keine Liste.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

AUSNAHMEN="tests/std-ohne-test.txt"
[ -f "$AUSNAHMEN" ] || { no "$AUSNAHMEN fehlt"; echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }

# Ausnahmen lesen; eine ohne Grund ist ein Fehler.
AUS_UNITS=""
while IFS= read -r zeile; do
  case "$zeile" in ''|'#'*) continue ;; esac
  unit="${zeile%%	*}"
  grund="${zeile#*	}"
  if [ "$grund" = "$zeile" ] || [ -z "$(printf '%s' "$grund" | tr -d '[:space:]')" ]; then
    no "Ausnahme '$unit' ohne Grund -- jede Zeile braucht <unit><TAB><Grund>"
    continue
  fi
  if [ ! -f "std/$unit.lyx" ]; then
    no "Ausnahme '$unit' nennt keine vorhandene Unit (std/$unit.lyx fehlt)"
    continue
  fi
  AUS_UNITS="$AUS_UNITS $unit"
done < "$AUSNAHMEN"

# Mit Wortgrenze. Eine reine PRAEFIXsuche traf `std.ml_full` als Referenz auf
# `std.ml` und `std.qt5_glx` als Referenz auf `std.qt5_gl` -- zwei der elf
# Units des Audits waeren damit still als geprueft durchgegangen. Dieselbe
# Falle wie in Rechtezuordnungen: ein Praefix trifft auch jeden Namen, den es
# noch gar nicht gibt.
# Dieses Skript selbst ist AUSGENOMMEN: sein eigener Kommentar nennt die Units
# des Audits beim Namen und machte sie damit zu ihrer eigenen Testreferenz --
# der Waechter meldete zwei der elf als geprueft, weil er sich selbst las.
referenziert() {  # $1 Unit -> 0 wenn in tests/ erwaehnt
  grep -rqE --exclude="$(basename "$0")" --exclude=std_kollisionen_bekannt.txt "std\.$1([^A-Za-z0-9_]|\$)" tests/ 2>/dev/null
}
ist_ausnahme() {  # $1 Unit
  case " $AUS_UNITS " in *" $1 "*) return 0 ;; esac
  return 1
}

GESAMT=0; MIT=0; OHNE=""; UEBERFLUESSIG=""
for datei in std/*.lyx; do
  unit="$(basename "$datei" .lyx)"
  GESAMT=$((GESAMT+1))
  if referenziert "$unit"; then
    MIT=$((MIT+1))
    ist_ausnahme "$unit" && UEBERFLUESSIG="$UEBERFLUESSIG $unit"
  else
    ist_ausnahme "$unit" || OHNE="$OHNE $unit"
  fi
done

echo "$GESAMT std-Units, $MIT mit Testreferenz"

if [ -z "$OHNE" ]; then
  ok "jede std-Unit hat eine Testreferenz oder eine begruendete Ausnahme"
else
  for unit in $OHNE; do
    fn="$(grep -c '^pub fn' "std/$unit.lyx")"
    no "std/$unit.lyx hat keine Testreferenz ($fn exportierte Funktionen) -- Test schreiben oder mit Grund in $AUSNAHMEN eintragen"
  done
fi

# Die Gegenseite: eine Ausnahme, die nicht mehr gebraucht wird, muss weg.
# Ohne diese Haelfte waere die Liste ein Ablagefach, und der Waechter waere nach
# dem ersten Eintrag blind (dieselbe Mechanik wie tests/known-red.txt).
if [ -z "$UEBERFLUESSIG" ]; then
  ok "keine ueberfluessige Ausnahme in $AUSNAHMEN"
else
  for unit in $UEBERFLUESSIG; do
    no "std/$unit.lyx wird getestet, steht aber noch als Ausnahme in $AUSNAHMEN -- Eintrag loeschen"
  done
fi

# Und die Pruefung, dass dieser Waechter ueberhaupt etwas sieht: eine Unit, die
# es nicht gibt, darf nicht als "referenziert" durchgehen.
if referenziert "gibtsnicht_xyzzy"; then
  no "die Erkennung meldet eine Referenz fuer eine Unit, die es nicht gibt -- der Waechter ist wirkungslos"
else
  ok "die Erkennung meldet keine Referenz fuer eine erfundene Unit -- sie misst wirklich"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
