# tests/lib/differenz_menge.sh — viele Programme durch die Differenzlaeufer
# (#3499, #3506). Erwartet ROOT, LYXC, PASS/FAIL und ok()/no().
# menge LOG DATEI... — Programme mit Sollwert, je Programm ein Lauf des
# Differenzlaeufers (#3463); rote Berichte werden ausgegeben.
menge() {
  local log="$1" f; shift
  [ $# -gt 0 ] || { no "keine Programme"; return; }
  printf '%s\n' "$@" | xargs -P"${DIFF_JOBS:-2}" -I{} bash -c 'bash "$0" "$1" >"$1.log" 2>&1' "$ROOT/tests/differenz_test.sh" {}
  : > "$log"
  for f in "$@"; do
    f="${f%.lyx}.lyx.log"
    if grep -q '^--- 1 PASS, 0 FAIL' "$f"; then PASS=$((PASS+1))
    else
      grep -v 'differenz_test\.sh: ' "$f" | grep -v '^--- ' | tee -a "$log"
      FAIL=$((FAIL+1))
    fi
  done
}
