#!/usr/bin/env bash
# tests/num_analyse_3652_test.sh — #3652: Genauigkeitspruefung (NUM002-NUM004)
# und --numeric-report mit den Zahlen des Epics #3646. Die Rechnung selbst
# entscheidet: Anzahl verletzter Eingaben, Gegenbeispiel und Fehlerwert.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# lauf <profil> <rumpf> [bereich] [accuracy]
lauf() {
  local prof="$1" rumpf="$2" typ="${3:-int64 range -1000..1000}" acc="${4:-@accuracy(abs: 0.000001, rel: 0.0)}"
  printf 'type Raw = %s;\n%s\n%s\nfn degrees(raw: Raw): f64 { %s }\nfn main(): int64 { return 0; }\n' "$typ" "$acc" "$prof" "$rumpf" > "$TMP/f.lyx"
  timeout 90 "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" -o "$TMP/f.out" --numeric-report > "$TMP/log" 2>&1; RC=$?
}
hat()   { grep -qF -- "$2" "$TMP/log" && ok "$1" || no "$1" "fehlt '$2': $(grep -v ^lyxc "$TMP/log" | head -6)"; }
nicht() { grep -qF -- "$2" "$TMP/log" && no "$1" "unerwartet '$2'" || ok "$1"; }

REF='var x: num := raw as num; var d: num := 10; return (x / d) as f64;'
P() { echo "@numeric(mode: precision, bits: $1)"; }
X() { echo "@numeric(mode: fixed, width: 32, frac: $1)"; }

lauf "$(P 24)" "$REF"; hat "p24 NUM003" NUM003; hat "p24 832" "ausserhalb: 832 von 2001"; hat "p24 Gegenbeispiel" "raw = 999"
lauf "$(X 16)" "$REF"; hat "fixed16 NUM003" NUM003; hat "fixed16 1600" "ausserhalb: 1600 von 2001"
lauf "$(X 18)" "$REF"; hat "fixed18 800" "ausserhalb: 800 von 2001"; hat "fixed18 raw 999" "raw = 999"; hat "fixed18 Fehler" "Fehler 1.526e-6, erlaubt 1.000e-6"
for f in 19 21; do
  lauf "$(X $f)" "$REF"; nicht "fixed$f besteht" NUM003; hat "fixed$f ausserhalb 0" "ausserhalb 0 von 2001"
done
lauf "$(X 22)" "$REF"; hat "fixed22 NUM002" NUM002; hat "fixed22 Grenze" "Wert 1000 des Parameters raw liegt ausserhalb von fixed<32,22>; hoechstens 21 Nachkommabits"
lauf "$(P 53)" "$REF"; nicht "p53 besteht" NUM003
# Die Felder des Berichts, Messwert und Schranke getrennt.
for feld in "Profil: precision bits=53 (Funktion" "Ziel: linux-x86_64" "Stufen: 1" "Rundung:" "Bereich: raw in -1000..1000" \
            "Toleranz: abs 1.000e-6, rel 0" "Nachweisweg: erschoepfend, 2001" "Bewiesene Schranke:" "Messwert: groesster Fehler" "Laufzeitpruefungen:"; do
  hat "Bericht: $feld" "$feld"
done

# Nur relative Toleranz: bei y = 0 muss r exakt 0 sein.
lauf "$(P 53)" "$REF" "int64 range -1000..1000" "@accuracy(rel: 0.000000000001)"; nicht "rel: besteht" NUM003
lauf "$(P 24)" "$REF" "int64 range -1000..1000" "@accuracy(rel: 0.000000001)"; hat "rel p24 NUM003" NUM003

# Grosser Bereich: statische Schranke reicht.
lauf "$(P 53)" "$REF" "int64 range -2000000000..2000000000"
hat "grosser Bereich bewiesen" "Nachweisweg: statische Schranke"
# Grosser Bereich, Toleranz zu eng: Gegenbeispiel aus Stichproben.
lauf "$(P 24)" "$REF" "int64 range -10000000..10000000"; hat "Stichprobe findet" NUM003
# NUM004: Schranke reicht nicht, kein Gegenbeispiel -- und KEINE Behauptung.
lauf "$(P 53)" 'var x: num := raw as num; var y: num := x * x - x * x; return y as f64;' "int64 range -2000000000..2000000000"
hat "NUM004" NUM004; hat "NUM004 sagt nichts aus" "keine Aussage"; nicht "NUM004 ohne Gegenbeispiel" "Gegenbeispiel:"
[ $RC -ne 0 ] && ok "NUM004 bricht ab" || no "NUM004 bricht ab" rc=$RC

# Eingaben, die das Format nicht fasst; Ueberlauf in Gleitkomma.
lauf "$(P 24)" "$REF" "int64 range 0..20000000"; hat "p24 Eingabe NUM002" NUM002
lauf "$(P 53)" 'var x: num := raw as num; x := x * 1.0e200 * 1.0e200; return x as f64;'; hat "Ueberlauf" "Ueberlauf"
# Divisor, der exakt null ist, aber gerundet nicht: kein Wert, NUM003.
lauf "$(P 53)" 'var x: num := raw as num; var y: num := x / (0.1 + 0.2 - 0.3); return y as f64;'; hat "exakt durch null" NUM003

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
