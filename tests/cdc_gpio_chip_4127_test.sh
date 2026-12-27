#!/usr/bin/env bash
# tests/cdc_gpio_chip_4127_test.sh -- #4127: hardware.gpio(chip: N) gibt /dev/gpiochipN frei
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
M='fn main(): int64 { return 0; }'
bau() { printf '%b\n' "$2" > "$TMP/$1.lyx"; rm -f "$TMP/$1"
  (cd "$TMP" && timeout 120 "$LYXC" "$1.lyx" --std-path="$ROOT" -o "$1" > "$1.o" 2>&1); }
gut() { if bau "$1" "$2"; then ok "$1"; else nok "$1: $(grep -a error "$TMP/$1.o" | head -3)"; fi; }
schlecht() { if bau "$1" "$3"; then nok "$1: uebersetzt"; return; fi
  if grep -aqF -- "$2" "$TMP/$1.o" && [ ! -e "$TMP/$1" ]; then ok "$1"; else nok "$1: $(grep -a 'error\|CDC' "$TMP/$1.o" | head -3)"; fi; }

regeln() { (cd "$TMP" && strace -f -o "$1.st" -e trace=openat "./$1" >/dev/null 2>&1); grep -o '"/dev/gpiochip[0-9]*"' "$TMP/$1.st" | sort -u | tr '\n' ' '; }
schlecht kein_literal "chip: braucht" "con C: int64 := 1;\n@capabilities([hardware.gpio(chip: C)])\n$M"
schlecht bereich "chip: ausserhalb" "@capabilities([hardware.gpio(chip: 256)])\n$M"
gut c1 "@capabilities([hardware.gpio(chip: 1), system.exit])\n$M"
gut c0 "@capabilities([hardware.gpio, system.exit])\n$M"
gut beide "@capabilities([hardware.gpio(chip: 0), hardware.gpio(chip: 1), system.exit])\n$M"
if command -v strace >/dev/null 2>&1; then
  for f in 'c1:"/dev/gpiochip1" ' 'c0:"/dev/gpiochip0" ' 'beide:"/dev/gpiochip0" "/dev/gpiochip1" '; do
    n="${f%%:*}"; soll="${f#*:}"; ist="$(regeln "$n")"
    if [ "$ist" = "$soll" ]; then ok "$n: $soll"; else nok "$n: erwartet $soll, ist $ist"; fi
  done
else
  echo "HINWEIS: strace fehlt, Regeln nicht geprueft"
fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
