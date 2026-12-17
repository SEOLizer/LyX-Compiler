#!/usr/bin/env bash
# tests/linter_ln2b_golden_test.sh — Golden-Faelle fuer W031..W040 (#3400, #3401,
# #3404, #3408). Aufbau und Auswertung wie tests/linter_golden_3409_test.sh,
# Faelle unter tests/lint-golden-ln2b/. Je Datei:
#   // GOLDEN: W0nn [Schalter...]   Kopf: welcher Code, mit welchen Schaltern
#   // KEINE                        optional: der Code darf GAR NICHT melden
#   ... // W0nn[=Text]              am Zeilenende: DIE ERWARTETE Meldung
# Verglichen werden Zeile UND vollstaendiger Text des Codes im Kopf; jede
# andere Zeile darf den Code NICHT melden (Positiv- und Negativprobe in einer
# Datei). Stilgruppe (W035, W036, W040): zusaetzlich die Gegenprobe OHNE
# --warn-all -- dort muss der Code schweigen (#2947).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0; XFAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

declare -A TEXT=(
  [W035]="if and else branch are identical"
  [W036]="nesting depth exceeds 5"
  [W037]="access to literal address 0 (null pointer) in"
  [W040]="case body is identical to the previous case"
)
STIL=" W035 W036 W040 "

# lint <datei> [--warn-all]  ->  stderr des Linters
lint() { ( ulimit -v 8000000; "$LYXC" "$1" --lint-only --std-path="$ROOT" $2 2>&1 >/dev/null ); }

for f in "$ROOT"/tests/lint-golden-ln2b/*.lyx; do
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

echo "PASS=$PASS FAIL=$FAIL XFAIL=$XFAIL"
[ "$FAIL" -eq 0 ]
