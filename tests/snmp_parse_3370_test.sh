#!/usr/bin/env bash
# tests/snmp_parse_3370_test.sh — #3370: SNMP-Antwort wird hinter dem SEQUENCE-KOPF
# gelesen (vorher: ASN1SkipValue - 1 stand auf dem letzten Byte, jede Antwort
# kam als version 0, errorStatus -1). Gemessen am Wert: version 1, requestId 7,
# errorStatus 0, INTEGER (Typ 2), Laenge 1, Wert 42.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
"$LYXC" --std-path="$ROOT" "$ROOT/tests/net/snmp_parse_3370.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1 || { echo "FAIL uebersetzen: $(tail -3 "$TMP/b.log")"; exit 1; }
OUT="$( ulimit -v 4000000; timeout 20 "$TMP/p" 2>&1 )"
if [ "$OUT" = "1 7 0 2 1 42" ]; then echo "PASS SNMPParseResponse: version 1, requestId 7, errorStatus 0, INTEGER 42"; echo "--- 1 PASS, 0 FAIL"; exit 0; fi
echo "FAIL SNMPParseResponse: '$OUT'"; echo "--- 0 PASS, 1 FAIL"; exit 1
