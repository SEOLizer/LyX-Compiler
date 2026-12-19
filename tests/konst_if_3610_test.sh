#!/usr/bin/env bash
# tests/konst_if_3610_test.sh -- #3610: @if auf importierte und Cast-Konstanten.
# Vorher nahm `@if (X)` bei einer importierten Konstante still den @else-Zweig (sema
# las den Knoten der Konstante in der Tabelle des Aufrufers: 0), und `con X: int64 :=
# 7 as int64` war in der Bedingung "nicht konstant". Gemessen wird die WIRKUNG: welcher
# Zweig ein Programm liefert, auf der Seite "wahr" und auf der Seite "falsch".
# Nur x86-64: der IR-Weg kennt fuer @if keine Benutzerkonstanten (eigene Luecke).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

mkdir -p "$TMP/tests/konst3610"
cat > "$TMP/tests/konst3610/k.lyx" <<'LYX'
unit tests.konst3610.k;
pub con C5: int64 := 5;
pub con C7: int64 := 7 as int64;
pub con C0: int64 := 0;
LYX

cat > "$TMP/a.lyx" <<'LYX'
unit main;
import tests.konst3610.k;
con L7: int64 := 7 as int64;
@if (C5) { fn w5(): int64 { return 1; } } @else { fn w5(): int64 { return 0; } }
@if (C7) { fn w7(): int64 { return 1; } } @else { fn w7(): int64 { return 0; } }
@if (C0) { fn w0(): int64 { return 1; } } @else { fn w0(): int64 { return 0; } }
@if (L7) { fn wl(): int64 { return 1; } } @else { fn wl(): int64 { return 0; } }
fn main(): int64 {
  PrintInt(w5()); PrintInt(w7()); PrintInt(w0()); PrintInt(wl());
  return 0;
}
LYX
ERW="1101"

if (cd "$TMP" && timeout 200 "$LYXC" --std-path="$TMP" "$TMP/a.lyx" -o "$TMP/a.bin" >"$TMP/a.log" 2>&1); then
  got=$(timeout 20 "$TMP/a.bin" | tr -d '\n')
  if [ "$got" = "$ERW" ]; then echo "PASS @if: $got"; PASS=1; FAIL=0
  else echo "FAIL @if: '$got' erwartet '$ERW'"; PASS=0; FAIL=1; fi
else
  echo "FAIL @if: uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/a.log")"; PASS=0; FAIL=1
fi
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
