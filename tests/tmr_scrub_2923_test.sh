#!/usr/bin/env bash
# tests/tmr_scrub_2923_test.sh -- Scrubbing fuer @redundant-Globale (#2923), in der
# Form, die der Bestand hergibt: ein Sweep AN SICHEREN PUNKTEN (VerifyIntegrity()),
# nicht periodisch. Abnahme-Zeile des Issues: Kopie verfaelschen, nicht lesen, Sweep,
# dann Kopie zuruecklesen -> geheilt. Gegenprobe ohne Sweep -> bleibt verfaelscht.
# NICHT abgedeckt (bleibt offen): Sweep-Intervall, Unterbrechungssicherheit, lokale
# Variablen (liegen im Rahmen, von aussen nicht erreichbar).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { # NAME BODY ERWARTET
  printf 'import src.std.io;\n@redundant var g: int64 := 11;\nfn main(): int64 {\n  var p: int64 := @g;\n  %s\n  return 0;\n}\n' "$2" > "$TMP/c.lyx"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c.$1" >/dev/null 2>&1; then no "$1" "uebersetzt nicht"; return; fi
  out="$("$TMP/c.$1" 2>/dev/null)"; rc=$?
  got="$(echo "$out" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "rc=$rc got='$got' want='$3'"; fi
}

# Gegenprobe: ohne Sweep bleibt die verfaelschte Kopie verfaelscht
lauf ohne_sweep_bleibt_verfaelscht 'poke64(p + 4096, 5); PrintLn(peek64(p + 4096));' "5"
# Abnahme: Sweep heilt die verfaelschte Kopie B und C; danach ist der Wert gesund
lauf sweep_heilt_kopie_b 'poke64(p + 4096, 5); PrintLn(VerifyIntegrity()); PrintLn(peek64(p + 4096));' "1 11"
lauf sweep_heilt_kopie_c 'poke64(p + 8192, 5); PrintLn(VerifyIntegrity()); PrintLn(peek64(p + 8192));' "1 11"
# Zaehler des Sweeps: gesund -> 0
lauf sweep_gesund 'PrintLn(VerifyIntegrity());' "0"

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
