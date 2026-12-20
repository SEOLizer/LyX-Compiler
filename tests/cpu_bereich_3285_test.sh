#!/usr/bin/env bash
# #3285: `@cpu(...)` auf oberster Ebene wirkt auf die FOLGENDEN Funktionen
# derselben Datei, nicht auf die Datei und nicht ueber Importe hinweg.
# Gemessen am Erzeugnis: popcnt (F3 48 0F B8) gibt es nur unter Zusage.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

zaehle() { LC_ALL=C grep -aobP '\xF3\x48\x0F\xB8' "$1" | wc -l; }
pruefe() { # name, quelltext, erwartete popcnt-Zahl, weitere lyxc-Schalter
  local n="$1" src="$2" soll="$3"; shift 3
  printf '%s\n' "$src" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if ! "$LYXC" --std-path="$ROOT" -I "$TMP" "$@" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/log" 2>&1; then
    echo "FAIL $n: uebersetzt nicht"; tail -3 "$TMP/log"; FAIL=$((FAIL+1)); return
  fi
  local ist; ist="$(zaehle "$TMP/c")"
  if [ "$ist" = "$soll" ]; then echo "PASS $n"; PASS=$((PASS+1))
  else echo "FAIL $n: popcnt=$ist erwartet $soll"; FAIL=$((FAIL+1)); fi
}
P='fn NAME(x: int64): int64 { return popcount(x); }'
a="${P/NAME/a}"; b="${P/NAME/b}"; c="${P/NAME/c}"
M='fn main(): int64 { return a(1)+b(1)+c(1)-3; }'

pruefe "ohne Direktive keine"            "$a
$b
$c
$M" 0
pruefe "nur die folgenden"               "$a
@cpu(avx2);
$b
$c
$M" 2
pruefe "baseline beendet den Bereich"    "$a
@cpu(avx2);
$b
@cpu(baseline);
$c
$M" 1
pruefe "--target-cpu wird nicht gesenkt" "$a
$b
@cpu(baseline);
$c
$M" 3 --target-cpu=avx2

printf 'unit cpuunit;\n@cpu(avx2);\npub fn u(x: int64): int64 { return popcount(x); }\n' > "$TMP/cpuunit.lyx"
printf 'unit ohne;\npub fn v(x: int64): int64 { return popcount(x); }\n' > "$TMP/ohne.lyx"
pruefe "Unit leckt nicht in Importeur und Nachbarunit" "import cpuunit;
import ohne;
fn m(x: int64): int64 { return popcount(x); }
fn main(): int64 { return m(1)+u(1)+v(1)-3; }" 1
pruefe "Importeur wirkt nicht in die Unit" "@cpu(avx2);
import ohne;
fn main(): int64 { return v(1)-1; }" 0

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
