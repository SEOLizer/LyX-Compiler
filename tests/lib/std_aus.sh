# tests/lib/std_aus.sh — Programm gegen die std des Repos uebersetzen, ausfuehren
# und die Ausgabe WORTGENAU vergleichen. Einbinden NACH lyxc_guard.sh.
# Setzt voraus: ROOT, LYXC. Stellschraube: AUS_FRIST (Sekunden, Vorgabe 30).
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

aus() { # name, quelltext, erwartete ausgabe
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/c.log" 2>&1; then
    echo "FAIL $1: uebersetzt nicht"; tail -5 "$TMP/c.log"; FAIL=$((FAIL+1)); return
  fi
  got="$(cd "$TMP" && ulimit -v 3000000 && timeout "${AUS_FRIST:-30}" ./c 2>&1)"; rc=$?
  if [ "$rc" -ne 0 ]; then echo "FAIL $1: rc=$rc '$got'"; FAIL=$((FAIL+1)); return; fi
  if [ "$got" = "$3" ]; then echo "PASS $1"; PASS=$((PASS+1))
  else echo "FAIL $1:"; diff <(printf '%s\n' "$3") <(printf '%s\n' "$got"); FAIL=$((FAIL+1)); fi
}

ende() { echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]; }
