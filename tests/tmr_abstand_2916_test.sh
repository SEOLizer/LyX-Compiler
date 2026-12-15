#!/usr/bin/env bash
# tests/tmr_abstand_2916_test.sh -- Kopien einer GLOBALEN @redundant-Variable liegen
# im Abstand CG_TMR_STRIDE (4096, #2916) statt direkt hintereinander.
# Beide Seiten gemessen: (a) die alte Nachbarzelle p+8 ist KEINE Kopie mehr --
# zwei benachbarte gleich falsche Zellen davor ueberstimmen den Wert nicht;
# (b) p+4096 und p+8192 SIND die Kopien B und C -- zwei davon gleich falsch
# ueberstimmen den richtigen Wert in A. Erst (a)+(b) zusammen belegen den Abstand.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

lauf() { # NAME ERWARTET BODY
  printf 'import src.std.io;\n@redundant var k: int64 := 11;\nfn main(): int64 {\n  var p: int64 := @k;\n  %s\n  PrintLn(k);\n  return 0;\n}\n' "$3" > "$TMP/c.lyx"
  rm -f "$TMP/c"
  if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c") >"$TMP/c.log" 2>&1; then
    echo "FAIL $1: uebersetzt nicht"; FAIL=$((FAIL+1)); return
  fi
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?
  if [ $rc -eq 0 ] && [ "$got" = "$2" ]; then echo "PASS $1"; PASS=$((PASS+1));
  else echo "FAIL $1: rc=$rc got='$got' want='$2'"; FAIL=$((FAIL+1)); fi
}

lauf gesund 11 ''
# (a) Nachbarzelle p+8 ist keine Kopie: zwei gleich falsche Zellen A und p+8
#     ueberstimmen 11 nicht, weil B und C (bei +4096/+8192) den Wert tragen.
lauf nachbar_kein_kopie 11 'poke64(p, 9); poke64(p + 8, 9);'
# (b) B und C liegen bei +4096 und +8192: zwei gleich falsche dort ueberstimmen A.
lauf kopien_bei_stride 9 'poke64(p + 4096, 9); poke64(p + 8192, 9);'

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
