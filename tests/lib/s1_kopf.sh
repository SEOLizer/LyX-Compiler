# Gemeinsamer Kopf der S1-Tests (tests/s1_*_test.sh).
# STD=<baum> uebersetzt gegen einen anderen Unit-Baum -- so wird der Test gegen
# den Vorstand gefahren, ohne den Arbeitsbaum anzufassen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STD="${STD:-$ROOT}"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# baue <name> [std-baum] -- aus TMP, damit das Arbeitsverzeichnis nicht den
# --std-path ueberstimmt.
baue() {
  ( cd "$TMP" && timeout 240 "$LYXC" --std-path="${2:-$STD}" "$TMP/$1.lyx" -o "$TMP/$1" ) >"$TMP/$1.bl" 2>&1 \
    && [ -x "$TMP/$1" ] && return 0
  nok "$1 uebersetzt nicht: $(grep -m2 -i 'error\|fehler' "$TMP/$1.bl")"
  return 1
}
# lauf <name> [argumente] -- Ausgabe nach $TMP/<name>.out
lauf() {
  local n="$1"; shift
  ( cd "$TMP" && ulimit -v 2000000 && timeout 60 "./$n" "$@" ) >"$TMP/$n.out" 2>&1
  local rc=$?
  [ "$rc" = 0 ] || nok "$n endet mit rc=$rc"
}
# soll <name> <zeile> <beschreibung>
soll() {
  if grep -qxF -- "$2" "$TMP/$1.out"; then ok "$3"
  else nok "$3: erwartet '$2', gemessen '$(grep -m1 -- "^${2%%=*}=" "$TMP/$1.out")'"; fi
}
ende() { echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" = 0 ]; }
