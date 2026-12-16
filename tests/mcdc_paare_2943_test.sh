#!/usr/bin/env bash
# tests/mcdc_paare_2943_test.sh -- Paarabdeckung (Masking-MC/DC) je Entscheidung (#2943, Teil 2).
# Handrechnung fuer die Entscheidung  (a && b) || c  mit m = 4a + 2b + c Argumenten
# (a, b, c aus Bit 2, 1, 0 von GetArgC()-1). Die Bedingungen werden in Auswertungsreihenfolge
# gezaehlt: 0 = a, 1 = b, 2 = c. Ein Paar fuer Bedingung i verlangt zwei Zeilen, in denen i
# ausgewertet wird, mit verschiedenem Wert und verschiedenem Ergebnis; jede andere Bedingung,
# die in BEIDEN Zeilen ausgewertet wurde, hat denselben Wert (Masking).
#   Lauf m=0 (a0 b0 c0): Ergebnis falsch; ausgewertet a, c        -> Zeile (0,0,0)
#   Lauf m=1 (a0 b0 c1): Ergebnis wahr;  ausgewertet a, c         -> Zeile (0,0,1)
#   Lauf m=4 (a1 b0 c0): Ergebnis falsch; ausgewertet a, b, c     -> Zeile (1,0,0)
#   Lauf m=6 (a1 b1 c0): Ergebnis wahr;  ausgewertet a, b         -> Zeile (1,1,0)
# Paare von Hand:  a: (0,0,0)F gegen (1,1,0)W, andere gemeinsam ausgewertet: keine.
#                  b: (1,0,0)F gegen (1,1,0)W, a=1 in beiden, c nur in (1,0,0) -> nicht gemeinsam.
#                  c: (0,0,0)F gegen (0,0,1)W, a=0 in beiden.
# Mit allen vier Laeufen ist jede Bedingung abgedeckt. Ohne (1,0,0) fehlt b. Ein einzelner Lauf
# deckt nichts ab (Paare brauchen zwei Zeilen).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
// (a && b) || c, a/b/c aus der Argumentanzahl
fn main(): int64 {
  var m: int64 := GetArgC() - 1;
  var a: int64 := (m >> 2) & 1;
  var b: int64 := (m >> 1) & 1;
  var c: int64 := m & 1;
  var r: int64 := 0;
  if ((a != 0 && b != 0) || c != 0) { r := 1; } else { r := 0; }
  return r;
}
LYX

if ! "$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit "$TMP/p.lyx" -o "$TMP/p" >"$TMP/p.err" 2>&1; then
  no uebersetzen "$(head -c 200 "$TMP/p.err")"; echo "PASS=$PASS FAIL=$FAIL"; exit 1
fi

# Laeufe m=0,1,4,6 einsammeln (je Lauf eine eigene .mcdc-Datei)
for m in 0 1 4 6; do
  args=(); k=0; while [ "$k" -lt "$m" ]; do args+=(x); k=$((k+1)); done
  rm -f "$TMP/p.mcdc"
  "$TMP/p" "${args[@]}" >/dev/null 2>&1
  if [ -s "$TMP/p.mcdc" ] && [ "$(stat -c %s "$TMP/p.mcdc")" -le 1048580 ]; then
    cp "$TMP/p.mcdc" "$TMP/run$m.mcdc"
  else
    no "lauf-m$m" "keine .mcdc-Datei (oder zu gross)"
  fi
done

bericht() { # NAME DATEIEN...
  local name="$1"; shift
  "$LYXC" --mcdc-bericht="$TMP/$name.txt" "$@" >"$TMP/$name.out" 2>&1
  echo $?
}

# 1. Alle vier Laeufe: jede Bedingung abgedeckt
rc=$(bericht vier "$TMP/run0.mcdc" "$TMP/run1.mcdc" "$TMP/run4.mcdc" "$TMP/run6.mcdc")
if [ "$rc" = 0 ] && grep -q "Bedingung 0: abgedeckt" "$TMP/vier.txt" \
   && grep -q "Bedingung 1: abgedeckt" "$TMP/vier.txt" && grep -q "Bedingung 2: abgedeckt" "$TMP/vier.txt" \
   && ! grep -q "NICHT abgedeckt" "$TMP/vier.txt"; then
  ok "vier-laeufe-alle-abgedeckt"
else no "vier-laeufe-alle-abgedeckt" "rc=$rc $(cat "$TMP/vier.txt" 2>/dev/null | tr '\n' ' ')"; fi

# 2. Ein einzelner Lauf (m=6): alle drei Luecken werden gemeldet
rc=$(bericht einzeln "$TMP/run6.mcdc")
n=$(grep -c "NICHT abgedeckt" "$TMP/einzeln.txt" 2>/dev/null || echo 0)
if [ "$rc" = 0 ] && [ "$n" = 3 ]; then ok "einzellauf-alle-luecken"; else no "einzellauf-alle-luecken" "rc=$rc luecken=$n"; fi

# 3. Ohne den Lauf m=4 (a1 b0 c0): genau b (Bedingung 1) fehlt, und das Paar wird genannt
rc=$(bericht drei "$TMP/run0.mcdc" "$TMP/run1.mcdc" "$TMP/run6.mcdc")
# Handrechnung: beobachtet wird (a1 b1 c0) -> wahr, also fehlt (a1 b0 c0) -> falsch
want3="Bedingung 1: NICHT abgedeckt -- beobachtet: Bedingung 1 = 1, Ergebnis wahr; fehlt: Bedingung 1 = 0, Ergebnis falsch, Bedingung 0 = 1 (uebrige beliebig)"
if [ "$rc" = 0 ] && grep -qF "$want3" "$TMP/drei.txt" \
   && grep -q "Bedingung 0: abgedeckt" "$TMP/drei.txt" && grep -q "Bedingung 2: abgedeckt" "$TMP/drei.txt"; then
  ok "ohne-m4-fehlt-b-benannt"
else no "ohne-m4-fehlt-b-benannt" "rc=$rc $(cat "$TMP/drei.txt" 2>/dev/null | tr '\n' ' ')"; fi

# 4. Pruefsumme verletzt: laut abgelehnt, rc != 0, kein Bericht
cp "$TMP/run4.mcdc" "$TMP/kaputt.mcdc"
printf 'X' | dd of="$TMP/kaputt.mcdc" bs=1 seek=100 conv=notrunc 2>/dev/null
rc=$(bericht kaputt "$TMP/run6.mcdc" "$TMP/kaputt.mcdc")
if [ "$rc" != 0 ] && grep -q "Pruefsumme falsch" "$TMP/kaputt.out" && [ ! -f "$TMP/kaputt.txt" ]; then
  ok "pruefsumme-abgelehnt"
else no "pruefsumme-abgelehnt" "rc=$rc $(head -c 160 "$TMP/kaputt.out")"; fi

# 5. Gegenseite: ohne --mcdc-laufzeit entsteht keine .mcdc-Datei und kein Dump
"$LYXC" --std-path="$ROOT" --target=linux "$TMP/p.lyx" -o "$TMP/q" >/dev/null 2>&1
rm -f "$TMP/q.mcdc"; "$TMP/q" x x >/dev/null 2>&1
if [ ! -f "$TMP/q.mcdc" ]; then ok "ohne-flag-keine-datei"; else no "ohne-flag-keine-datei" "q.mcdc entstanden"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
