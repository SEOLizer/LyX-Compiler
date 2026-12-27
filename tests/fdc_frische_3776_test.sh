#!/usr/bin/env bash
# tests/fdc_frische_3776_test.sh -- #3776: F01-F03 an std.fdc_frische, dazu je
# Kernregel eine fehlerhafte Fassung der Unit, die die Probe erkennen muss
# (FDC-16), und der Beweis der Zeitbedingung FdcFrisch.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
P="$ROOT/tests/fdc_frische_3776_probe.lyx"

if "$LYXC" "$P" --std-path="$ROOT" -o "$TMP/p" > "$TMP/log" 2>&1; then
  timeout 120 "$TMP/p" > "$TMP/aus" 2>&1; rc=$?
  [ $rc -eq 0 ] && grep -qx 'fehler=0' "$TMP/aus" && ok || no "F01-F03" "rc=$rc $(head -5 "$TMP/aus")"
else no "Bau" "$(grep -m3 error "$TMP/log")"; fi

kopie() {  # <name> <sed>
  rm -rf "${TMP:?}/m"; mkdir -p "$TMP/m/std"
  cp "$ROOT"/std/*.lyx "$TMP/m/std/"
  sed -i "$2" "$TMP/m/std/fdc_frische.lyx"
  cmp -s "$TMP/m/std/fdc_frische.lyx" "$ROOT/std/fdc_frische.lyx" && { no "$1" "Mutant aendert nichts"; return 1; }
  return 0
}
# mutant <name> <sed> <erwarteter Befund>
mutant() {
  kopie "$1" "$2" || return
  cp "$P" "$TMP/m/p.lyx"
  ( cd "$TMP/m" && "$LYXC" p.lyx --std-path="$TMP/m" -o p > log 2>&1 ) || { no "$1" "Bau $(grep -m2 error "$TMP/m/log")"; return; }
  timeout 120 "$TMP/m/p" > "$TMP/m/aus" 2>&1
  grep -qF -- "FAIL $3" "$TMP/m/aus" && ok || no "$1" "nicht erkannt: $(head -3 "$TMP/m/aus")"
}
mutant "Altersgrenze um eins" 's/tSpaet - aLo > maxAlter/tSpaet - aLo >= maxAlter/' "F01 gueltig"
mutant "Alter ab juengster Zeit" 's/tSpaet - aLo > maxAlter/tSpaet - aHi > maxAlter/;s/tSpaet - bLo > maxAlter/tSpaet - bHi > maxAlter/' "Aufzaehlung"
mutant "Zukunft erlaubt" 's/if (aHi > tFrueh)/if (false)/' "F02 Zukunft"
mutant "Abstand nur eine Richtung" 's/if (bHi - aLo > maxAbstand)/if (false)/' "F02 Abstand"
mutant "Reparatur verjuengt" 's/poke64(k, wert);/poke64(k, wert); poke64(k + 16, peek64(k + 16) + 1);/' "Reparatur"
mutant "Ableiten nimmt juengste Zeit" 's/if (peek64(b + 16) < lo)/if (peek64(b + 16) > lo)/' "abgeleitet alt"
mutant "Ruecksprung uebersehen" 's/if (jetzt < peek64(u + 16))/if (false)/' "Ruecksprung gemeldet"
mutant "Epoche nicht geprueft" 's/return peek64(m + 40) == peek64(peek64(m + 32) + 8);/return true;/' "Neustart verwirft"
mutant "Uhrendomaene nicht geprueft" 's/{ return FDC_FR_E_UHR; }/{ }/' "F03 fremde Uhr"
mutant "Umrechnung ohne Fehlergrenze" 's/versatz - fehler;/versatz;/;s/versatz + fehler;/versatz;/' "F03 Beziehung mit Fehler"
mutant "Einheit nicht geprueft" 's/{ return FDC_FR_E_EINHEIT; }/{ }/' "Einheit"
mutant "Verwerfen ignoriert" 's/ || peek64(m + 64) == 0) { return FDC_FR_E_UNGUELTIG/) { return FDC_FR_E_UNGUELTIG/' "verworfen"

# ── Beweis der Zeitbedingung (lineare Arithmetik, alle Zeiten im Bereich) ──
printf 'import std.fdc_frische;\nfn main(): int64 { return 0; }\n' > "$TMP/g.lyx"
{ printf 'model frische version 1\nsymbol std.fdc_frische.FdcFrisch\n'
  for n in aLo aHi bLo bHi tFrueh tSpaet maxAlter maxAbstand; do echo "input $n: int64 [-2305843009213693952 .. 2305843009213693952]"; done
  echo 'ensures (result == 0) == (aHi <= tFrueh && bHi <= tFrueh && tSpaet - aLo <= maxAlter && tSpaet - bLo <= maxAlter && aHi - bLo <= maxAbstand && bHi - aLo <= maxAbstand)'
} > "$TMP/m.fdc"
# beweis <name> <std-Wurzel> <Status>
beweis() {
  cp "$TMP/g.lyx" "$2/g_beweis.lyx" 2>/dev/null
  ( cd "$2" && timeout 600 "$LYXC" g_beweis.lyx --std-path="$2" -o "$TMP/g" --fdc-model "$TMP/m.fdc" --evidence-report "$TMP/r.json" > "$TMP/log" 2>&1 ) \
    || { no "$1" "$(grep -m3 -E 'error|LYX' "$TMP/log")"; return; }
  got="$(python3 -c 'import json,sys
for p in json.load(open(sys.argv[1]))["obligations"]:
    if p["id"].endswith("/fdc_ensures_1"): print(p["status"])' "$TMP/r.json")"
  [ "$got" = "$3" ] && ok || no "$1" "erwartet $3, ist $got: $(grep -m2 ensures "$TMP/log")"
}
mkdir -p "$TMP/w/std" && cp "$ROOT"/std/*.lyx "$TMP/w/std/" && beweis "Beweis FdcFrisch" "$TMP/w" PASS
kopie "Beweis Mutant" 's/tSpaet - bLo > maxAlter/tSpaet - bHi > maxAlter/' && beweis "Beweis Mutant" "$TMP/m" FAIL

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
