#!/usr/bin/env bash
# tests/ffi_herkunft_2202_test.sh — FFI-Vertrauen beim Import haengt an der
# Herkunft der Datei, nicht am Unit-Namen (#2202).
#
# Bis 1.2.20C galt jede Unit `std.*`/`src.*` als Binding-Layer und durfte ein
# unbekanntes FFI-Symbol deklarieren. Der Resolver sucht aber ZUERST relativ
# zum Arbeitsverzeichnis — ein mitgeliefertes `std/` neben dem Programm wurde
# als std.* aufgeloest und bekam das Vertrauen, ohne es zu beantragen.
#
# Beide Seiten (eine allein waere auch von der alten Fassung erfuellt):
#   1. dieselbe Unit im genannten Baum (--std-path) darf es weiterhin;
#   2. eine gleichnamige aus dem Arbeitsverzeichnis eines fremden Projekts
#      wird fail-closed abgewiesen;
#   3. dasselbe fremde Projekt, das seinen eigenen Baum ausdruecklich als
#      --std-path nennt, bekommt das Vertrauen — die Entscheidung liegt beim
#      Aufrufer, nicht beim uebersetzten Baum.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"
# #3182: Die Sonde liegt in einem EIGENEN Baum, nicht in $ROOT/std/. Bis
# 1.3.3B schrieb dieser Test seine Sonde in den geteilten Baum und loeschte
# sie mitten im Lauf wieder -- waehrend andere Tests in demselben Baum
# uebersetzen. Der Messpunkt haengt damit an einem Zustand, den der Test
# nicht allein herstellt. Ein eigener Baum, ueber --std-path genannt, ist
# dieselbe Form, die Fall 3 schon fuehrt.
BAUM="$TMP/baum"
SONDE="$BAUM/std/_ffi_herkunft_sonde.lyx"
mkdir -p "$BAUM/std"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

UNIT='unit std._ffi_herkunft_sonde;
extern fn lyx_herkunft_unbekannt(a: int64): int64 link "libherkunft.so";
pub fn sonde(): int64 { return 1; }'
MAIN='import std._ffi_herkunft_sonde;
fn main(): int64 { return sonde() - 1; }'

# 1. Im genannten Baum: vertrauenswuerdig.
printf '%s\n' "$UNIT" > "$SONDE"
printf '%s\n' "$MAIN" > "$TMP/main1.lyx"
out=$(cd "$BAUM" && "$LYXC" --std-path="$BAUM" "$TMP/main1.lyx" -o "$TMP/p1" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then
  no "Baum" "$(lyxc_guard_grund "$rc")"
elif [ "$rc" -eq 0 ]; then
  ok "Unit aus --std-path darf unbekanntes FFI-Symbol deklarieren"
else no "Baum" "abgewiesen: $(echo "$out" | grep -m1 -i error)"; fi

# 2. Fremdes Projekt mit eigenem std/: abgewiesen.
mkdir -p "$TMP/projekt/std"
printf '%s\n' "$UNIT" > "$TMP/projekt/std/_ffi_herkunft_sonde.lyx"
printf '%s\n' "$MAIN" > "$TMP/projekt/main.lyx"
# Der genannte Baum ist hier ein DRITTER, der die Sonde nicht fuehrt -- damit
# nur die Projektkopie gefunden werden kann, ohne eine Datei zu loeschen, die
# ein anderer Lauf gerade braucht (#3182).
mkdir -p "$TMP/leerer_baum/std"
out=$(cd "$TMP/projekt" && "$LYXC" --std-path="$TMP/leerer_baum" main.lyx -o "$TMP/p2" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then
  no "Arbeitsverzeichnis" "$(lyxc_guard_grund "$rc")"
elif [ "$rc" -ne 0 ] && echo "$out" | grep -q "Fail-Closed"; then
  ok "gleichnamige Unit aus dem Arbeitsverzeichnis fail-closed"
else no "Arbeitsverzeichnis" "rc=$rc — std/ neben dem Programm bekam das Vertrauen (Bypass)"; fi

# 3. Dasselbe Projekt nennt sich selbst als Baum: Vertrauen auf Antrag.
out=$(cd "$TMP/projekt" && "$LYXC" --std-path=. main.lyx -o "$TMP/p3" 2>&1); rc=$?
if lyxc_guard_abgebrochen "$rc" "$out"; then
  no "ausdruecklich" "$(lyxc_guard_grund "$rc")"
elif [ "$rc" -eq 0 ]; then ok "mit --std-path=. ausdruecklich vertrauenswuerdig"
else no "ausdruecklich" "rc=$rc: $(echo "$out" | grep -m1 -i error)"; fi

echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
