#!/bin/bash
# #3536: Parse-Fehler im match-Muster (Struct-Feldmuster) ließ den Parser endlos
# drehen. Die Schleife in _parseMatch verbrauchte bei einem Token, das weder
# Feldname, `,` noch `}` ist, nichts — `case A { x: 1 ; }` hing ohne Ende.
#
# Gemessen wird die WIRKUNG: lyxc muss mit Parse-Fehler (rc 1) zurueckkehren,
# nicht im Zeitlimit (rc 124). Gegenprobe: ein gueltiges Struct-Muster
# uebersetzt und fuehrt sich richtig aus (rc 3).

cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS + 1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# Erwartet: Parse-Fehler, Rueckkehr mit rc 1 (124 = Endlosschleife).
endlos_pruefen() {
  local name="$1" src="$2"
  printf '%s\n' "$src" > "$TMP/$name.lyx"
  $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1
  local rc=$?
  if [ "$rc" = 1 ] && grep -q "Parse error" "$TMP/$name.log"; then
    ok "$name: Parse-Fehler, rc 1"
  else
    no "$name: rc=$rc (erwartet 1 mit Parse error; 124 = Endlosschleife)"
  fi
}

endlos_pruefen struct_semikolon 'fn f() { match c { case A { x: 1 ; } => {} } }
fn main(): int64 { return 0; }'
endlos_pruefen struct_leer_semi 'fn f() { match c { case A { ; } => {} } }
fn main(): int64 { return 0; }'
endlos_pruefen nach_fehler_match 'fn f() { match c { case _ => {} G } m match r { case E => {} } }
fn main(): int64 { return 0; }'

# Gegenprobe: gueltiges Struct-Muster mit Literal- und Wildcard-Feld.
cat > "$TMP/gut.lyx" <<'LYXEOF'
type P = struct { x: int64; y: int64; }
fn main(): int64 {
  var p: P;
  p.x := 1;
  p.y := 7;
  match p { case P { x: 1, y: _ } => { return 3; } }
  return 0;
}
LYXEOF
if $LYXC "$TMP/gut.lyx" -o "$TMP/gut" > "$TMP/gut.log" 2>&1; then
  "$TMP/gut"; GR=$?
  if [ "$GR" = 3 ]; then ok "gueltiges Struct-Muster fuehrt sich aus (rc 3)"
  else no "gueltiges Struct-Muster: rc=$GR statt 3"; fi
else
  no "gueltiges Struct-Muster uebersetzt nicht: $(head -1 "$TMP/gut.log")"
fi

echo "parser_endlos: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
