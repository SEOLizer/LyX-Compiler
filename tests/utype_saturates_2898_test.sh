#!/usr/bin/env bash
# #2898: `utype ... saturates LO..HI` klemmt. Gemessen wird der WERT, je Grenze
# beidseitig und im Inneren (eine Klemmung, die immer die Grenze liefert, waere
# von den Randfaellen allein erfuellt). Entscheidung: konstante Werte ausserhalb
# werden abgewiesen wie bei `range`. IR-Ziele weisen `saturates` laut ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
baue() { printf '%s\n' "$1" > "$TMP/c.lyx"; rm -f "$TMP/c"; shift
  "$LYXC" --std-path="$ROOT" "$@" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/log" 2>&1; }
ausgabe() { # name, quelltext, erwartet
  if ! baue "$2"; then bad "$1: uebersetzt nicht: $(tail -2 "$TMP/log")"; return; fi
  local got; got="$(timeout 10 "$TMP/c" 2>&1)"
  [ "$got" = "$3" ] && ok "$1" || bad "$1: '$got' erwartet '$3'"
}

H='import std.io;
utype P: Pct = 1 saturates 0..100;
utype N: Grad = 1 saturates -50..50;
utype A: Stk = 1 saturates 10..20;
utype R: Pct2 = 1 range 0..100;
utype W: Pct3 = 1 wraps 0..100;
fn z(v: int64) { PrintInt(v); PrintStr(" "); }'

ausgabe "Grenzen beidseitig und innen" "$H
fn main(): int64 {
  var a: int64 := 101; var b: int64 := -1; var c: int64 := 42;
  var p: P := a as P; z(p as int64);
  var q: P := b as P; z(q as int64);
  var r: P := c as P; z(r as int64);
  var n: N := (0 - a) as N; z(n as int64);
  n := a as N; z(n as int64);
  n := (0 - c) as N; z(n as int64);
  var s: A := b as A; z(s as int64);
  s := a as A; z(s as int64);
  s := 15; z(s as int64);
  return 0;
}" "100 0 42 -50 50 -42 10 20 15 "

ausgabe "Rechenergebnis und Feld klemmen" "$H
type K = struct { v: P; };
fn main(): int64 {
  var p: P := 60; var q: P := p * 3; z(q as int64);
  q += p; z(q as int64);
  var x: int64 := 90; var y: P := x as P; q := p - y; z(q as int64);
  var k: K; k.v := p * 2; z(k.v as int64);
  return 0;
}" "100 100 0 100 "

ausgabe "wraps und saturates am selben Bereich" "$H
fn main(): int64 {
  var x: int64 := 150;
  var w: W := x as W; z(w as int64);
  var s: P := x as P; z(s as int64);
  return 0;
}" "49 100 "

if baue "$H
fn main(): int64 { var x: int64 := 150; var r: R := x as R; return 0; }"; then
  got="$(timeout 10 "$TMP/c" 2>&1)"; rc=$?
  [ "$rc" -ne 0 ] && echo "$got" | grep -q "out of range" && ok "range bricht weiter ab" || bad "range bricht nicht ab (rc=$rc $got)"
else bad "range uebersetzt nicht"; fi

if baue "$H
fn main(): int64 { var p: P := 150; return 0; }"; then bad "Literal ueber der Grenze nicht abgewiesen (Entscheidung: abweisen)"
elif grep -q "ausserhalb der Grenzen" "$TMP/log"; then ok "Literal ueber der Grenze abgewiesen"
else bad "Literal: falsche Meldung: $(tail -2 "$TMP/log")"; fi

ausgabe "saturates bleibt Bezeichner" 'import std.io;
fn main(): int64 { var saturates: int64 := 3; PrintInt(saturates); return 0; }' "3"

for t in arm64 riscv64; do
  if baue "$H
fn main(): int64 { return 0; }" --target=$t; then bad "$t nimmt saturates still an"
  elif grep -q "saturates.*nicht umgesetzt" "$TMP/log"; then ok "$t weist saturates ab"
  else bad "$t: falsche Meldung: $(tail -2 "$TMP/log")"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
