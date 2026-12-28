#!/usr/bin/env bash
# tests/lyu_objcode_4135_test.sh — #4135: eine .lyu aus `--compile-unit` ohne
# weitere Schalter linkt auf x86 (Objektabbild ist Voreinstellung). Gemessen am
# Wert; --without-objcode laesst das Abbild weg und wird weiter laut abgewiesen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
printf 'unit k;\npub fn dreifach(x: int64): int64 { return x * 3; }\n' > "$TMP/k.lyx"
printf 'import k;\nfn main(): int64 { PrintInt(dreifach(14)); return 0; }\n' > "$TMP/m.lyx"
lauf() {   # <name> <Schalter...>
  local d="$TMP/$1"; shift; mkdir -p "$d"; cp "$TMP/m.lyx" "$d/"
  (ulimit -v 4000000; timeout 60 "$LYXC" "$@" --std-path="$ROOT" --compile-unit "$TMP/k.lyx" -o "$d/k.lyu") >"$d/u.log" 2>&1 || return 2
  (cd "$d" && ulimit -v 4000000 && timeout 60 "$LYXC" --std-path="$ROOT" -I. m.lyx -o m) >"$d/m.log" 2>&1
}
if lauf voreinstellung && out=$("$TMP/voreinstellung/m") && [ "$out" = 42 ]; then echo "PASS voreinstellung"
else echo "FAIL voreinstellung: $(grep -i -m1 error "$TMP/voreinstellung/m.log") '${out:-}'"; FAIL=1; fi
if lauf ohne --without-objcode; then echo "FAIL --without-objcode: linkt trotzdem"; FAIL=1
elif grep -q "ohne Objektcode" "$TMP/ohne/m.log"; then echo "PASS --without-objcode wird abgewiesen"
else echo "FAIL --without-objcode: anderer Grund: $(tail -2 "$TMP/ohne/m.log" "$TMP/ohne/u.log")"; FAIL=1; fi
exit $FAIL
