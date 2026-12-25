#!/usr/bin/env bash
# tests/num_cli_3649_test.sh — #3649: --numeric-*, Rangfolge Funktion > Unit >
# Kommandozeile, NUM001, Warnung bei wirkungslosem CLI-Modus. Geprueft wird die
# effektive Strategie an Meldung/Bericht.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# lauf <quelle> [Schalter...] -> $TMP/log, rc in $RC
lauf() {
  printf '%s\n' "$1" > "$TMP/f.lyx"; shift
  rm -f "$TMP/f.out"
  timeout 60 "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" -o "$TMP/f.out" "$@" > "$TMP/log" 2>&1; RC=$?
}
hat()   { grep -qF -- "$2" "$TMP/log" && ok "$1" || no "$1" "fehlt '$2': $(head -5 "$TMP/log")"; }
nicht() { grep -qF -- "$2" "$TMP/log" && no "$1" "unerwartet '$2'" || ok "$1"; }

MAIN='fn main(): int64 { return 0; }'
F='fn d(raw: int8): f64 { var x: num := raw as num; return (x / 10) as f64; }'
A='@accuracy(abs: 0.000001)'
P24='@numeric(mode: precision, bits: 24)'
P53='@numeric(mode: precision, bits: 53)'
CP53="--numeric-mode=precision --numeric-precision=53"
CFIX="--numeric-mode=fixed --numeric-fixed-width=32 --numeric-fraction-bits=19"
CADA="--numeric-mode=adaptive --numeric-precision=24 --numeric-max-precision=53"

# Nur CLI: jedes Ganzprofil kommt an.
lauf "$A"$'\n'"$F"$'\n'"$MAIN" $CP53 --numeric-report;  hat "CLI precision" "precision bits=53 (Kommandozeile)"
lauf "$A"$'\n'"$F"$'\n'"$MAIN" $CFIX --numeric-report;  hat "CLI fixed"     "fixed width=32 frac=19 (Kommandozeile)"
lauf "$A"$'\n'"$F"$'\n'"$MAIN" $CADA --numeric-report;  hat "CLI adaptive"  "adaptive bits=24 max_bits=53 (Kommandozeile)"
lauf "$A"$'\n'"$F"$'\n'"$MAIN";        hat "ohne Profil"   "NUM001"

# Unit schlaegt CLI, Funktion schlaegt Unit und CLI; Abweichung mit Herkunft.
lauf "$P24;"$'\n'"$A"$'\n'"$F"$'\n'"$MAIN" $CP53
hat "Unit vor CLI" "precision bits=24 (Unit, Zeile 1)"
hat "Abweichung Unit gemeldet" "NUM: Hinweis: Zeile 3 nutzt precision bits=24 (Unit, Zeile 1) statt precision bits=53 (Kommandozeile)"
lauf "$P53;"$'\n'"$A"$'\n'"$P24"$'\n'"$F"$'\n'"$MAIN" $CFIX
hat "Funktion vor Unit und CLI" "precision bits=24 (Funktion, Zeile 3)"
hat "Abweichung Funktion gemeldet" "(Funktion, Zeile 3) statt fixed width=32 frac=19 (Kommandozeile)"
lauf "$A"$'\n'"$P53"$'\n'"$F"$'\n'"$MAIN" $CP53
nicht "gleiches Profil: kein Hinweis" "NUM: Hinweis"

# Widerspruch und Unvollstaendigkeit der Kommandozeile: NUM001, rc 2.
widerspricht() {
  local n="$1"; shift
  lauf "$MAIN" "$@"
  [ $RC -eq 2 ] && ok "$n rc" || no "$n rc" "rc=$RC"
  hat "$n" "NUM001"
}
widerspricht "Modus fehlt"        --numeric-precision=53
widerspricht "Bits fehlen"        --numeric-mode=precision
widerspricht "fremder Parameter"  --numeric-mode=precision --numeric-precision=53 --numeric-fraction-bits=3
widerspricht "zwei Modi"          --numeric-mode=precision --numeric-mode=fixed
widerspricht "zwei Werte"         --numeric-mode=precision --numeric-precision=24 --numeric-precision=53
widerspricht "unbekannter Modus"  --numeric-mode=exact
widerspricht "Text statt Zahl"    --numeric-mode=precision --numeric-precision=x
widerspricht "frac 32"            --numeric-mode=fixed --numeric-fixed-width=32 --numeric-fraction-bits=32
widerspricht "adaptive ohne max"  --numeric-mode=adaptive --numeric-precision=24

# CLI ohne Nutzer: Warnung, aber kein Fehler.
lauf "$MAIN" $CP53
[ $RC -eq 0 ] && ok "CLI ohne num uebersetzt" || no "CLI ohne num" "rc=$RC"
hat "CLI ohne num warnt" "--numeric-mode erreicht keine Funktion"
lauf "$MAIN"; nicht "ohne CLI keine Warnung" "--numeric-mode"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
