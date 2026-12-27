#!/usr/bin/env bash
# tests/fdc_config_3772_test.sh -- #3772: K01-K04 an std.fdc_config, dazu je
# eine fehlerhafte Fassung der Unit, die die Probe erkennen muss (FDC-16).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
P="$ROOT/tests/fdc_config_3772_probe.lyx"

if "$LYXC" "$P" --std-path="$ROOT" -o "$TMP/p" > "$TMP/log" 2>&1; then
  timeout 120 "$TMP/p" "$TMP/cfg" > "$TMP/aus" 2>&1; rc=$?
  [ $rc -eq 0 ] && grep -qx 'fehler=0' "$TMP/aus" && ok || no "K01-K04" "rc=$rc $(head -5 "$TMP/aus")"
else no "Bau" "$(grep -m3 error "$TMP/log")"; fi

# mutant <name> <sed> <erwarteter Befund>
mutant() {
  rm -rf "${TMP:?}/m"; mkdir -p "$TMP/m/std"
  cp "$ROOT"/std/*.lyx "$TMP/m/std/"
  sed -i "$2" "$TMP/m/std/fdc_config.lyx"
  cmp -s "$TMP/m/std/fdc_config.lyx" "$ROOT/std/fdc_config.lyx" && { no "$1" "Mutant aendert nichts"; return; }
  cp "$P" "$TMP/m/p.lyx"
  ( cd "$TMP/m" && "$LYXC" p.lyx --std-path="$TMP/m" -o p > log 2>&1 ) || { no "$1" "Bau $(grep -m2 error "$TMP/m/log")"; return; }
  timeout 120 "$TMP/m/p" "$TMP/m/cfg" > "$TMP/m/aus" 2>&1
  grep -qF -- "FAIL $3" "$TMP/m/aus" && ok || no "$1" "nicht erkannt: $(head -3 "$TMP/m/aus")"
}
mutant "Snapshot an Ort und Stelle beschrieben" \
  's/var neu: int64 := _snap(erwartet + 1, warn, fatal, .*);$/var neu: int64 := alt; poke64(alt, erwartet + 1); poke64(alt + 8, warn); poke64(alt + 16, fatal);/' "K01 alter Halter"
mutant "Revision nicht geprueft" 's/else if (peek64(alt) != erwartet)/else if (false)/' "K03 zweiter"
mutant "Grenze um eins verschoben" 's/warn < fatal \&\&/warn <= fatal \&\&/' "K02 gleiche Grenzen"
mutant "Pruefsumme nicht verglichen" 's/ || _summe(t, z) != peek64(w + 32)//' "K04 veraendert"
mutant "Aktive Vorgaenge ignoriert" 's/ \&\& peek64(s + 16) > 0) { e/ \&\& false) { e/' "ablehnen"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
