#!/usr/bin/env bash
# #3201: `limit(N)` an allen Schleifenformen und `exhausted`. Gemessen wird die
# Ausgabe (Durchlaeufe und Block), nicht nur der Rueckgabewert. Je Form:
# noetig sind N-1, N und N+1 Durchlaeufe; break im N-ten; continue; Schachtelung.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

ZIELE="linux"
command -v ${QEMU_ARM64:-qemu-fehlt} >/dev/null && ZIELE="$ZIELE arm64"
command -v ${QEMU_RISCV64:-qemu-fehlt} >/dev/null && ZIELE="$ZIELE riscv64"
lauf() { case "$1" in arm64) ${QEMU_ARM64:-qemu-fehlt} "$2";; riscv64) ${QEMU_RISCV64:-qemu-fehlt} "$2";; *) "$2";; esac; }
baue() { printf '%s\n' "$1" > "$TMP/c.lyx"; rm -f "$TMP/c"; shift
  "$LYXC" --std-path="$ROOT" -I "$TMP" "$@" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/log" 2>&1; }
aus() { # name, quelltext, erwartete ausgabe, erwarteter rc
  for t in $ZIELE; do
    if ! baue "$2" --target=$t; then bad "$1 [$t]: uebersetzt nicht: $(grep -i error "$TMP/log" | head -3)"; continue; fi
    local got rc; got="$(lauf $t "$TMP/c" 2>&1)"; rc=$?
    [ "$got" = "$3" ] && [ "$rc" = "${4:-0}" ] && ok "$1 [$t]" || bad "$1 [$t]: rc=$rc '$got' erwartet rc=${4:-0} '$3'"
  done
}
weist() { # name, quelltext, meldung
  if baue "$2"; then bad "$1: angenommen"
  elif grep -qF "$3" "$TMP/log"; then ok "$1"
  else bad "$1: falsche Meldung: $(grep -i error "$TMP/log" | head -3)"; fi
}

H='import std.io;
fn z(v: int64) { PrintInt(v); PrintStr(" "); }
fn x() { PrintStr("E "); }'

# Jede Form zaehlt hier 0..n-1; SCHLEIFE nutzt `n` und `c` (Durchlaufzaehler).
declare -A F
F[while]='var j: int64 := 0; while (j < n) limit(3) { z(j); c := c + 1; j := j + 1; }'
F[forto]='for j := 0 to n - 1 limit(3) { z(j); c := c + 1; }'
F[forin]='for j in 0..n - 1 do limit(3) { z(j); c := c + 1; }'
F[range]='for j in range(n) limit(3) { z(j); c := c + 1; }'
F[cstil]='for j := 0; j < n; j++ limit(3) { z(j); c := c + 1; }'
F[downto]='for j := n - 1 downto 0 limit(3) { z(n - 1 - j); c := c + 1; }'
for f in while forto forin range cstil downto; do
  aus "$f N-1/N/N+1" "$H
fn lauf(n: int64) { var c: int64 := 0; ${F[$f]} exhausted { x(); } PrintStr(\"| \"); }
fn main(): int64 { lauf(2); lauf(3); lauf(4); return 0; }" "0 1 | 0 1 2 | 0 1 2 E | "
done
# repeat fuehrt den Rumpf mindestens einmal aus und zaehlt wie oben ab 0.
aus "repeat N-1/N/N+1" "$H
fn lauf(n: int64) { var j: int64 := 0; repeat { z(j); j := j + 1; } until (j >= n) limit(3) exhausted { x(); } PrintStr(\"| \"); }
fn main(): int64 { lauf(2); lauf(3); lauf(4); return 0; }" "0 1 | 0 1 2 | 0 1 2 E | "

aus "break im N-ten Durchlauf, continue zaehlt" "$H
fn main(): int64 {
  for j := 0 to 9 limit(3) { if (j == 2) { break; } z(j); } exhausted { x(); }
  var k: int64 := 0;
  repeat { k := k + 1; if (k > 0) { continue; } } until (k > 9) limit(3) exhausted { z(k); }
  for j in range(9) limit(3) { continue; } exhausted { x(); }
  return 0;
}" "0 1 3 E "

aus "geschachtelt: Zaehler je Eintritt neu, nur der eigene Block" "$H
fn main(): int64 {
  for i := 0 to 1 limit(5) {
    for j := 0 to 4 limit(2) { z(j); } exhausted { x(); }
  } exhausted { PrintStr(\"AUSSEN \"); }
  return 0;
}" "0 1 E 0 1 E "

aus "break/continue im Block meinen die aeussere Schleife; return" "$H
fn f(): int64 { while (true) limit(1) { } exhausted { return 7; } return 0; }
fn main(): int64 {
  for i := 0 to 5 {
    for j := 0 to 5 limit(1) { } exhausted { if (i == 0) { continue; } if (i == 2) { break; } }
    z(i);
  }
  while (true) limit(1) { } exhausted { var w: int64 := 1; switch (w) { case 1: { break; } default: { break; } } }
  z(f());
  return 0;
}" "1 7 "

aus "ohne exhausted bricht jede Form ab" "$H
fn main(): int64 { for j := 0; j < 9; j++ limit(2) { z(j); } return 0; }" "0 1 Schleifenschranke ueberschritten: limit(2)" 1
aus "repeat ohne exhausted bricht ab, con-Schranke" "$H
con M: int64 := 2;
fn main(): int64 { repeat { z(1); } until (false) limit(M); return 0; }" "1 1 Schleifenschranke ueberschritten: limit(M)" 1

printf 'unit eh;\npub con UG: int64 := 2;\npub fn g(): int64 { var c: int64 := 0; for i := 0 to 9 limit(UG) { c := c + 1; } exhausted { c := c + 100; } return c; }\n' > "$TMP/eh.lyx"
aus "in einer Unit und mit importierter Konstante" "$H
import eh;
fn main(): int64 { z(g()); for i := 0 to 9 limit(UG) { } exhausted { x(); } return 0; }" "102 E "

aus "exhausted und limit bleiben Bezeichner" "$H
fn main(): int64 { var exhausted: int64 := 1; var limit: int64 := 2; exhausted := exhausted + limit; z(exhausted); return 0; }" "3 "

# Jede Form: break im N-ten Durchlauf (kein Block), continue zaehlt, als innere
# Schleife geschachtelt. Rumpf haengt jeweils hinter dem Zaehler j = 0,1,2,...
declare -A K R
K[while]='var j: int64 := 0; while (j < 9) limit(3)';   R[while]='j := j + 1;'
K[forto]='for j := 0 to 8 limit(3)';                    R[forto]=''
K[forin]='for j in 0..8 limit(3)';                      R[forin]=''
K[range]='for j in range(9) limit(3)';                  R[range]=''
K[cstil]='for j := 0; j < 9; j++ limit(3)';             R[cstil]=''
K[downto]='for j := 8 downto 0 limit(3)';               R[downto]=''
for f in while forto forin range cstil downto repeat; do
  if [ $f = repeat ]; then
    BR='var j: int64 := 0; repeat { if (j == 2) { break; } z(j); j := j + 1; } until (j > 8) limit(3) exhausted { x(); }'
    CO='var j: int64 := 0; repeat { j := j + 1; if (j > 0) { continue; } } until (j > 8) limit(3) exhausted { x(); }'
  else
    v='j'; [ $f = downto ] && v='8 - j'
    BR="${K[$f]} { if ($v == 2) { break; } z($v); ${R[$f]} } exhausted { x(); }"
    CO="${K[$f]} { ${R[$f]} continue; } exhausted { x(); }"
  fi
  aus "$f break im N-ten, continue, geschachtelt" "$H
fn a() { $BR }
fn b() { $CO }
fn d() { for i := 0 to 1 { $BR $(printf ' ') } }
fn main(): int64 { a(); PrintStr(\"| \"); b(); PrintStr(\"| \"); d(); return 0; }" "0 1 | E | 0 1 0 1 "
done

aus "C-artig mit leerem Schritt" "$H
fn main(): int64 { var n: int64 := 9; for i := 0; i < n; limit(3) { z(i); n := n - 1; } exhausted { x(); } return 0; }" "0 0 0 E "

M='fn main(): int64 {'
weist "break im Block, Schleife steht nur in einem switch" "$M switch (1) { case 1: { while (true) limit(1) { } exhausted { break; } break; } default: { break; } } return 0; }" "ohne umgebende Schleife"
weist "geschachtelte fn erbt die Schleife nicht" "$M while (true) limit(1) { fn h() { while (true) limit(1) { } exhausted { break; } } } return 0; }" "ohne umgebende Schleife"
weist "exhausted ohne limit (while)" "$M var i: int64 := 0; while (i < 1) { i := 1; } exhausted { } return 0; }" "verlangt eine Schranke"
weist "exhausted ohne limit (for)"   "$M for i := 0 to 1 { } exhausted { } return 0; }" "verlangt eine Schranke"
weist "exhausted ohne limit (repeat)" "$M repeat { } until (true) exhausted { } return 0; }" "verlangt eine Schranke"
weist "limit(0) an repeat"           "$M repeat { } until (true) limit(0); return 0; }" "limit(0) an repeat"
weist "limit(con 0) an repeat"       "con N0: int64 := 0; $M repeat { } until (true) limit(N0); return 0; }" "limit(0) an repeat"
weist "berechnete Schranke (for)"    "$M var n: int64 := 3; for i := 0 to 9 limit(n) { } return 0; }" "verlangt eine Konstante"
weist "berechnete Schranke (Ausdruck)" "$M var n: int64 := 3; for i := 0 to 9 limit(n + 1) { } return 0; }" "verlangt eine Konstante"
weist "break im Block ohne Schleife" "$M while (true) limit(1) { } exhausted { break; } return 0; }" "ohne umgebende Schleife"
weist "continue im Block ohne Schleife" "$M for i := 0 to 9 limit(1) { } exhausted { continue; } return 0; }" "ohne umgebende Schleife"
weist "Laufvariable im Block unsichtbar" "$M for i := 0 to 9 limit(1) { } exhausted { var q: int64 := i; } return 0; }" "undefined symbol 'i'"
weist "Rumpfvariable im Block unsichtbar" "$M while (true) limit(1) { var r: int64 := 1; } exhausted { var q: int64 := r; } return 0; }" "undefined symbol 'r'"

# @wcet: N*(1+I)+E. Schleife 3 mit innerer 2 = 9, Block mit 4 -> 13.
W='fn f(n: int64) { for i := 0 to n limit(3) { for j := 0 to 1 { } } exhausted { for k := 0 to 3 { } } }
fn main(): int64 { f(1); return 0; }'
if baue "@wcet(13) $W"; then ok "@wcet(13) genuegt"; else bad "@wcet(13): $(grep -i wcet "$TMP/log" | head -2)"; fi
if baue "@wcet(12) $W"; then bad "@wcet(12) angenommen (E oder I nicht gezaehlt)"; else ok "@wcet(12) zu knapp"; fi
for s in 'for i := 0; i < n; i++ limit(3) { }' 'var i: int64 := 0; repeat { i := i + 1; } until (i > n) limit(3);' 'for i in range(n) limit(3) { }' 'for i in 0..n limit(3) { }'; do
  if baue "@wcet(3) fn f(n: int64) { $s }
fn main(): int64 { f(1); return 0; }"; then ok "@wcet zaehlt: ${s%%\{*}"; else bad "@wcet weist ab: $s: $(grep -i wcet "$TMP/log" | head -2)"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
