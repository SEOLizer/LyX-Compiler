#!/bin/bash
# #3576: `return` ohne `;` in einer Prozedur (ohne Rueckgabetyp) nahm die
# Folgezeile als Wert. Lyx ist zeilenumbruchfrei, `return` plus Ausdruck in der
# naechsten Zeile wurde also still zur Rueckgabe. Jetzt meldet der Parser laut
# "`;` fehlt nach `return`" (rc 1).
#
# Gegenproben: In einer Funktion MIT Rueckgabetyp bleibt `return` + Wert in der
# Folgezeile gueltig (rc 5), und ein blankes `return` in einer Prozedur mit
# folgender `}` bleibt gueltig (rc 3).

cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS + 1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# Prozedur mit Wert in der Folgezeile: laut abweisen.
cat > "$TMP/laut.lyx" <<'LYXEOF'
var g: int64 := 1;
fn p() {
  return
  g := 2;
}
fn main(): int64 {
  p();
  return g;
}
LYXEOF
$LYXC "$TMP/laut.lyx" -o "$TMP/laut" > "$TMP/laut.log" 2>&1
rc=$?
if [ "$rc" = 1 ] && grep -q '`;` fehlt nach `return`' "$TMP/laut.log"; then
  ok "Prozedur: return ohne ; und Wert in der Folgezeile wird laut abgewiesen (rc 1)"
else
  no "Prozedur: rc=$rc, Meldung fehlt: $(head -1 "$TMP/laut.log")"
fi

# Mit Rueckgabetyp ist der Umbruch gueltig und liefert den Wert.
cat > "$TMP/typ.lyx" <<'LYXEOF'
fn f(): int64 {
  return
  5;
}
fn main(): int64 { return f(); }
LYXEOF
if $LYXC "$TMP/typ.lyx" -o "$TMP/typ" > "$TMP/typ.log" 2>&1; then
  "$TMP/typ"; GR=$?
  if [ "$GR" = 5 ]; then ok "Funktion mit Rueckgabetyp: return + Wert in der Folgezeile (rc 5)"
  else no "Funktion mit Rueckgabetyp: rc=$GR statt 5"; fi
else
  no "Funktion mit Rueckgabetyp uebersetzt nicht: $(head -1 "$TMP/typ.log")"
fi

# Blankes return in einer Prozedur, `}` folgt: gueltig.
cat > "$TMP/blank.lyx" <<'LYXEOF'
fn p() {
  return
}
fn main(): int64 {
  p();
  return 3;
}
LYXEOF
if $LYXC "$TMP/blank.lyx" -o "$TMP/blank" > "$TMP/blank.log" 2>&1; then
  "$TMP/blank"; GR=$?
  if [ "$GR" = 3 ]; then ok "Prozedur: blankes return vor } (rc 3)"
  else no "Prozedur: blankes return: rc=$GR statt 3"; fi
else
  no "Prozedur: blankes return uebersetzt nicht: $(head -1 "$TMP/blank.log")"
fi

echo "return_semikolon: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
