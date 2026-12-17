#!/usr/bin/env bash
# tests/linter_golden_3409_test.sh — #3409: Golden-File-Tests fuer die Linter-
# Codes, die bis dahin KEIN Test auswertete.
#
# Anlass: ein Mutationstest am Linter (209 Mutanten, 65 getoetet) zeigte, dass
# sich W003, W005, W007, W008, W010, W012, W013, W014, W017 und W018
# abschalten, in der Zeile verschieben oder im Text kuerzen lassen, ohne dass
# ein Test rot wird. `tests/regression/lint/*.lyx` uebersetzen nur und drucken
# "PASS"; verglichen wird dort nichts.
#
# Aufbau: tests/lint-golden/*.lyx. Jede Datei traegt
#   // GOLDEN: W0nn [Schalter...]    Kopf: welcher Code, mit welchen Schaltern
#                                    (--warn-all, --target=win64, ...)
#   // KEINE                         optional: der Code darf in dieser Datei
#                                    GAR NICHT melden (Negativdatei)
#   // ROT: #nnnn                    optional: bekannt rot, Issue (siehe unten)
#   ... // W0nn[=Text]               am Zeilenende: DIE ERWARTETE Meldung
# Erwartet wird die Meldung dieses Codes in genau diesen Zeilen, mit dem
# vollstaendigen Text (Tabelle unten; bei W008 der Name, `// W008=x`). Jede
# andere Zeile darf diesen Code NICHT melden — die Positiv- und die
# Negativprobe stecken so in einer Datei und werden beide gemessen.
# Verglichen wird nur der Code im Kopf: andere Codes an denselben Stellen
# (etwa W007 neben W014) haengen den Test nicht an fremde Defekte.
#
# Stilgruppe (W003, W004, W005, W013, W017, W018): zusaetzlich die Gegenprobe OHNE
# --warn-all — dort muss der Code schweigen (#2947).
#
# ROT-Eintraege: der Fall laeuft mit, ein Fehlschlag zaehlt als erwartet. Wird
# er gruen, ist das ein FAIL (Eintrag und Kopfzeile entfernen), damit die
# Liste nicht still veraltet.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0; XFAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

declare -A TEXT=(
  [W003]="variable should use camelCase naming"
  [W004]="function should use PascalCase naming"
  [W005]="constant should use UPPER_CASE || PascalCase naming"
  [W007]="empty block {}"
  [W010]="non-void function has no guaranteed return path"
  [W012]="implicit int/float conversion in binary operation"
  [W013]="float to int cast may lose precision"
  [W014]="empty else block"
  [W017]="function exceeds 60 lines"
  [W018]="cyclomatic complexity exceeds 15"
  [W021]="comparison of a comparison result; 'a >= x & a <= y' parses as 'a >= (x & a) <= y' -- use && / ||"
  [W022]="division by literal zero"
  [W023]="shift count outside 0..63"
  [W024]="duplicate case value"
  [W027]="expression statement has no effect"
)
STIL=" W003 W004 W005 W013 W017 W018 W028 W030 "

# lint <datei> [--warn-all]  ->  stderr des Linters
lint() { ( ulimit -v 8000000; "$LYXC" "$1" --lint-only --std-path="$ROOT" $2 2>&1 >/dev/null ); }

for f in "$ROOT"/tests/lint-golden/*.lyx; do
  n="$(basename "$f")"
  head="$(grep -m1 '^// GOLDEN:' "$f" | sed 's#^// GOLDEN: *##')"
  code="${head%% *}"
  flags="${head#"$code"}"; flags="${flags# }"
  keine=0; grep -q '^// KEINE' "$f" && keine=1
  rot="$(grep -m1 '^// ROT:' "$f" | sed 's#^// ROT: *##')"
  if [ -z "$code" ]; then no "$n" "Kopfzeile '// GOLDEN: W0nn' fehlt"; continue; fi

  # Erwartung aus den Zeilenmarken: "<zeile> <code> <text>"
  want="$(awk -v c="$code" '
    match($0, "// " c "(=.*)?[[:space:]]*$") {
      m = substr($0, RSTART); sub("^// " c, "", m); sub("[[:space:]]+$", "", m)
      print NR " " c " " substr(m, 2)
    }' "$f")"
  # Text aus der Tabelle, wo die Marke keinen eigenen traegt
  want="$(printf '%s\n' "$want" | while read -r ln cd tx; do
    [ -z "$ln" ] && continue
    [ -z "$tx" ] && tx="${TEXT[$cd]}"
    echo "$ln $cd $tx"
  done)"

  out="$(lint "$f" "$flags")"
  if printf '%s' "$out" | grep -qiE 'error|Parse error'; then
    no "$n" "Probe uebersetzt nicht: $(printf '%s' "$out" | grep -iE 'error' | head -2 | tr '\n' ' ')"
    continue
  fi
  got="$(printf '%s\n' "$out" | grep -E ": $code( |\$)" | sed -E "s#^.*/?[^:]+\.lyx:([0-9]+): ($code) ?#\1 \2 #" | sort -n)"
  want_sorted="$(printf '%s\n' "$want" | sort -n)"

  if [ -n "$rot" ]; then
    if [ "$got" = "$want_sorted" ] && [ -n "$want_sorted" ]; then
      no "$n" "ROT-Eintrag ($rot) ist gruen geworden — Kopfzeile '// ROT:' entfernen"
    else
      echo "XFAIL $n (bekannt rot, $rot)"; XFAIL=$((XFAIL+1))
    fi
    continue
  fi

  if [ -z "$want_sorted" ] && [ "$keine" = 0 ]; then no "$n" "keine Erwartung markiert ('// $code' am Zeilenende)"; continue; fi
  if [ "$got" = "$want_sorted" ]; then
    if [ "$keine" = 1 ]; then ok "$n: $code schweigt ($flags)"; else
    ok "$n: $code in $(printf '%s\n' "$want_sorted" | wc -l) Zeile(n), sonst still"; fi
  else
    no "$n" "erwartet:
$want_sorted
bekommen:
${got:-(keine $code-Meldung)}"
  fi

  # Gegenprobe der Stilgruppe: ohne --warn-all schweigt der Code
  case "$STIL" in
    *" $code "*)
      out2="$(lint "$f" "")"
      if printf '%s' "$out2" | grep -qE ": $code( |\$)"; then
        no "$n (ohne --warn-all)" "$code meldet trotz Stilgruppe: $(printf '%s' "$out2" | grep -E ": $code" | head -1)"
      else
        ok "$n: $code schweigt ohne --warn-all (Stilgruppe)"
      fi ;;
  esac
done

# #3393-#3398: die Sonden mit `// EXPECT Wnnn` (Skill lyx-linter-test) -- sie
# vergleichen ALLE Codes einer Datei, nicht nur den im Kopf. Fehlt der Skill
# (er steht unter dem ignorierten .claude/skills), entfaellt der Teil.
P="$ROOT/.claude/skills/lyx-linter-test"
if [ -f "$P/scripts/lintprobe.sh" ]; then
  pout="$(LYXC="$LYXC" bash "$P/scripts/lintprobe.sh" "$P"/examples/ln2a_*.lyx 2>&1)"
  if [ $? -eq 0 ]; then ok "Sonden ln2a_*: $(printf '%s' "$pout" | tail -1)"; else no "Sonden ln2a_*" "$(printf '%s' "$pout" | grep -v '^PASS' | head -5)"; fi
fi

echo "PASS=$PASS FAIL=$FAIL XFAIL=$XFAIL"
[ "$FAIL" -eq 0 ]
