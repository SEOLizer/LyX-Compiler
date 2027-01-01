# Gemeinsames fuer die Tests der x86-Erweiterungen (#2663, #3296, #2896).
# Wertnachweise gelten nur mit "PROVEN <merkmal>"; SKIP ist kein Nachweis.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1: ${2:-}"; }

# baue <quelle> <ausgabe> [flags...]
baue() {
  local q=$1 a=$2; shift 2
  if ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$@" "$q" -o "$a" ) >"$a.log" 2>&1 && [ -x "$a" ]; then
    ok "$(basename "$a") uebersetzt"; return 0
  fi
  no "$(basename "$a") uebersetzt nicht" "$(grep -m1 -i error "$a.log")"; return 1
}
folge() { xxd -p "$1" | tr -d '\n' | grep -q "$2"; }
hat()    { if folge "$1" "$3"; then ok "$2 steht im Erzeugnis"; else no "$2 fehlt" "$3"; fi; }
hatnicht() { if folge "$1" "$3"; then no "$2 steht OHNE Zusage im Erzeugnis" "$3"; else ok "$2 fehlt ohne Zusage"; fi; }

# bricht_ab <binaer> <name>: Aufruf ohne Zusage endet laut, nicht mit SIGILL.
bricht_ab() {
  local aus rc
  aus="$( "$1" 2>&1 )"; rc=$?
  if [ "$rc" -ne 0 ] && [ "$rc" -lt 128 ] && echo "$aus" | grep -q "nicht zugesagt"; then ok "$2 ohne Zusage: lauter Abbruch (rc $rc)"
  else no "$2 ohne Zusage" "rc=$rc $aus"; fi
}

# wert <binaer> <merkmal> <erwartete Schlusszeile>
wert() {
  local aus rc
  aus="$( ulimit -v 4000000; timeout 900 "$1" 2>&1 )"; rc=$?
  echo "$aus" | sed 's/^/    /'
  if echo "$aus" | grep -q "^KEIN-MERKMAL"; then
    echo "SKIP $2: diese CPU hat das Merkmal nicht -- KEIN Nachweis der Werte"
    if [ "$rc" -eq 0 ] && echo "$aus" | grep -q "$3"; then ok "$2: Rueckfall rechnet richtig"; else no "$2: Rueckfall" "rc=$rc"; fi
  elif [ "$rc" -eq 0 ] && echo "$aus" | grep -q "$3"; then
    ok "$2 Werte"; echo "PROVEN $2"
  else
    no "$2 Werte" "rc=$rc"
  fi
}

ende() { echo ""; echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]; }
