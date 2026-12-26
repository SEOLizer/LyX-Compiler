#!/usr/bin/env bash
# tests/dec_profile_test.sh — #3696 (fixed 32/F) und #3697 (adaptiv 24->53):
# Vollraster 2001 Schwellen x 2001 Eingaben je Profil ohne Abweichung; die
# Markierung darf keinen Abbruch der Wertfunktion entfernen (DEC004), und zwar
# genau dann, wenn das unmarkierte Programm wirklich abbricht.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
bau() { rm -f "$2"; "$LYXC" "$1" --std-path="$ROOT" -o "$2" "${@:3}" > "$TMP/bau.log" 2>&1; }
meld() { grep -m3 -E 'error|DEC|NUM|Eingabe' "$TMP/bau.log"; }

P53='mode: precision, bits: 53'
AD='mode: adaptive, bits: 24, max_bits: 53'
F19='mode: fixed, width: 32, frac: 19'

# Vollraster. Unmarkiert liegen am Grenzpunkt 384 (adaptiv) bzw. 800 (fixed)
# Entscheidungen falsch, obwohl der Wertvertrag haelt -- markiert keine.
for fall in "$AD|384" "$F19|800" "mode: fixed, width: 32, frac: 20|800" "mode: fixed, width: 32, frac: 21|800"; do
  prof="${fall%|*}"
  for m in "mit|0" "ohne|${fall#*|}"; do
    python3 -I "$ROOT/tests/lib/dec_erzeuge.py" raster "$TMP/r.lyx" "$prof" "${m%|*}"
    if bau "$TMP/r.lyx" "$TMP/r" && [ "$("$TMP/r")" = "4004001 ${m#*|}" ]; then ok "Raster $prof ${m%|*} Markierung: ${m#*|} falsch"
    else no "Raster $prof ${m%|*}" "$(meld) $("$TMP/r" 2>&1 | head -2)"; fi
  done
done

# prog <numeric> <abs> <ausdruck> <praefix> [bereich]
prog() {
  cat > "$TMP/p.lyx" <<LYX
import std.io;
type Raw = int64 range ${5:--1000..1000};
@accuracy(abs: $2, rel: 0.0)
@numeric($1)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return ($3) as f64; }
fn main(): int64 {
  var v: int64 := -1000; var f: int64 := 0;
  while (v <= 1000) { var raw: Raw := v; $4 if (degrees(raw) >= 20.3) { f := f + 1; } v := v + 1; }
  PrintInt(f); PrintStr(" "c);
  var r: Raw := 203;
  var anzeige: f64 := degrees(r);
  PrintInt((anzeige * 1000000.0) as int64);
  return 0;
}
LYX
}

# Profile, die den Wertvertrag verletzen, bleiben NUM-Fehler; DEC nennt die Stelle.
for prof in 'mode: fixed, width: 32, frac: 16' 'mode: fixed, width: 32, frac: 18' 'mode: precision, bits: 24'; do
  prog "$prof" 0.000001 'x / 10' '@decision(exact)'
  if ! bau "$TMP/p.lyx" "$TMP/p" && grep -q NUM003 "$TMP/bau.log" && grep -q '@decision-Vergleich in Zeile' "$TMP/bau.log" && [ ! -e "$TMP/p" ]; then ok "NUM003 mit Stelle: $prof"
  else no "NUM003 $prof" "$(meld)"; fi
done

# Normale Rueckgabe und Messwertuebernahme bleiben, wie das Profil sie liefert.
for prof in "$AD" "$F19" "$P53"; do
  prog "$prof" 0.000001 'x / 10' ''; bau "$TMP/p.lyx" "$TMP/p"; ohne="$("$TMP/p" 2>&1)"
  prog "$prof" 0.000001 'x / 10' '@decision(exact)'; bau "$TMP/p.lyx" "$TMP/p"; mit="$("$TMP/p" 2>&1)"
  if [ "${mit% *}" = 798 ] && [ -n "${ohne#* }" ] && [ "${mit#* }" = "${ohne#* }" ]; then ok "Rueckgabewert unveraendert: $prof (${mit#* })"
  else no "Rueckgabe $prof" "ohne='$ohne' mit='$mit' $(meld)"; fi
done

# Abbruch: DEC004 genau dann, wenn das unmarkierte Programm zur Laufzeit abbricht.
# Toleranzen an der ULP-Grenze -- so wird die Nachrechnung der Laufzeitpruefung
# (num_pruefung._nimmtAn) gegen die echte gemessen.
ab=0; an=0
for t in 0.00000000000002 0.00000000000005 0.0000000000001 0.0000000000003; do
  for e in 'x / 10' '(x / 10) * 10' 'x * 3 / 7' 'x * 0.1 + 0.3' '(x * 7 - 3) / 70' 'x / 3' 'x / 7 + 1 / 3'; do
    prog "$AD" "$t" "$e" ''
    bau "$TMP/p.lyx" "$TMP/p" || { grep -q NUM003 "$TMP/bau.log" || no "Bau $t $e" "$(meld)"; continue; }
    lauf="$("$TMP/p" 2>&1)"
    prog "$AD" "$t" "$e" '@decision(exact)'
    if grep -q NUM_ACCURACY_UNPROVEN <<<"$lauf"; then
      ab=$((ab+1))
      bau "$TMP/p.lyx" "$TMP/p"; { grep -q DEC004 "$TMP/bau.log" && [ ! -e "$TMP/p" ]; } || no "Abbruch ohne DEC004: $t $e" "$(meld)"
    else
      an=$((an+1))
      bau "$TMP/p.lyx" "$TMP/p" && "$TMP/p" > /dev/null 2>&1 || no "DEC004 ohne Abbruch: $t $e" "$(meld)"
    fi
  done
done
if [ $ab -ge 5 ] && [ $an -ge 5 ]; then ok "adaptiv: $ab Abbruchfaelle abgewiesen, $an abbruchfreie freigegeben"; else no "adaptiv Differenz" "ab=$ab an=$an"; fi

# Festkomma: int32-Ueberlauf eines Zwischenwerts bricht ab -> DEC004.
F21='mode: fixed, width: 32, frac: 21'
prog "$F21" 0.000001 '(x * 3 - x * 2) / 10' ''
if bau "$TMP/p.lyx" "$TMP/p" && "$TMP/p" 2>&1 | grep -q 'Ueberlauf im Festkommaformat'; then ok "fixed: unmarkiert bricht ab"; else no "fixed Ueberlauf Laufzeit" "$(meld)"; fi
prog "$F21" 0.000001 '(x * 3 - x * 2) / 10' '@decision(exact)'
if ! bau "$TMP/p.lyx" "$TMP/p" && grep -q 'DEC004.*abbrechen' "$TMP/bau.log" && grep -q 'Eingabe: -1000' "$TMP/bau.log" && [ ! -e "$TMP/p" ]; then ok "fixed: DEC004"; else no "fixed DEC004" "$(meld)"; fi

# Zu grosser Bereich: ohne Durchrechnen kein Beleg.
for prof in "$AD" 'mode: fixed, width: 32, frac: 8'; do
  prog "$prof" 0.01 'x / 10' '@decision(exact)' '-1000000..1000000'
  if ! bau "$TMP/p.lyx" "$TMP/p" && grep -q 'DEC004.*nicht belegt' "$TMP/bau.log" && [ ! -e "$TMP/p" ]; then ok "DEC004 weiter Bereich: $prof"
  else no "weiter Bereich $prof" "$(meld)"; fi
done

# Bericht nennt das Profil, unter dem freigegeben wurde.
for fall in "$AD|\"mode\":\"adaptive\",\"bits\":24,\"max_bits\":53" "$F19|\"mode\":\"fixed\",\"width\":32,\"frac\":19"; do
  prog "${fall%|*}" 0.000001 'x / 10' '@decision(exact)'
  if bau "$TMP/p.lyx" "$TMP/p" --numeric-report && grep -qF "${fall#*|}" "$TMP/bau.log" && grep -qF '"target":"linux-x86_64","backend":"direct"' "$TMP/bau.log"; then ok "Bericht ${fall%|*}"
  else no "Bericht ${fall%|*}" "$(grep -m1 decision-report "$TMP/bau.log" | cut -c1-300)"; fi
done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
