#!/bin/bash
# #3575: `unit Name` und `extern fn ... link "lib"` ohne `;` überlasen den
# Code bis zum naechsten `;`. Das `;` ist seit #3514 optional. Der Scan
# verbrauchte dabei Deklarationen, ohne etwas zu melden: `con K` nach einem
# `unit` ohne `;` fehlte danach still.
#
# Gemessen wird die WIRKUNG am Programmlauf: die uebersprungene Konstante
# liefert ihren Wert (rc 5), die Funktion hinter dem extern-Linkstring bleibt
# erhalten (rc 7). Gegenprobe: mit `;` geht es wie bisher.

cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS + 1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# lauf NAME ERWARTET: Quelle von stdin, uebersetzen, Rueckgabewert pruefen.
lauf() {
  local name="$1" erwartet="$2"
  cat > "$TMP/$name.lyx"
  if ! $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1; then
    no "$name: uebersetzt nicht: $(grep -m1 -i error "$TMP/$name.log")"
    return
  fi
  "$TMP/$name"; local rc=$?
  if [ "$rc" = "$erwartet" ]; then ok "$name: Rueckgabewert $rc"
  else no "$name: Rueckgabewert $rc statt $erwartet"; fi
}

lauf unit_ohne_semikolon 5 <<'LYXEOF'
unit m1
con K: int64 := 5;
fn main(): int64 { return K; }
LYXEOF

lauf unit_mit_semikolon 5 <<'LYXEOF'
unit m1;
con K: int64 := 5;
fn main(): int64 { return K; }
LYXEOF

lauf extern_ohne_semikolon 7 <<'LYXEOF'
@cap(system.ffi)
extern fn pow(b: f64, e: f64): f64 link "libm.so.6"
fn main(): int64 { return 7; }
LYXEOF

lauf extern_mit_semikolon 7 <<'LYXEOF'
@cap(system.ffi)
extern fn pow(b: f64, e: f64): f64 link "libm.so.6";
fn main(): int64 { return 7; }
LYXEOF

echo "unit_extern_semikolon: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
