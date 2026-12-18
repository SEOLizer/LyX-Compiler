#!/usr/bin/env bash
# tests/tmr_sweep_vektor_3447_test.sh -- Sweep am Eintritt vektorisierter Schleifen (#3447 Punkt 3).
# Eine elementweise Schleife (#2194) laeuft in der Vektorfassung; die skalare Fassung wird
# uebersprungen und traegt damit keinen Sweep. Kopie B wird verfaelscht, add8 laeuft
# (Vektorweg, 64 Elemente, getrennte Felder), dann wird B direkt gelesen.
# Mit --tmr-sweep=schleife --tmr-sweep-periode=1 muss B geheilt sein (11). Gegenproben:
# ohne Schalter bleibt B verfaelscht (5); eine NICHT vektorisierbare Schleife mit demselben
# Schalter heilt ueber ihren eigenen Sweep (11). Die Vektorfassung ist am Erzeugnis gezaehlt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
_v="$(dirname "$0")/lib/vektorzahl.sh"; [ -f "$_v" ] || _v="$(dirname "$0")/../lib/vektorzahl.sh"; . "$_v"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

VEC='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn add8(a: int64, b: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { poke8(c + i, (peek8(a + i) + peek8(b + i)) & 0xFF); i := i + 1; }
}
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  var a: int64 := alloc(64); var b: int64 := alloc(64); var c: int64 := alloc(64);
  add8(a, b, c, 64);
  PrintLn(peek64(p + 4096));
  return 0;
}'
# Gleiche Schleife, aber mit Aufruf im Rumpf: nicht vektorisierbar, laeuft skalar.
SKA='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn nop(x: int64): int64 { return x; }
fn add8(a: int64, b: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { poke8(c + i, nop(peek8(a + i) + peek8(b + i)) & 0xFF); i := i + 1; }
}
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  var a: int64 := alloc(64); var b: int64 := alloc(64); var c: int64 := alloc(64);
  add8(a, b, c, 64);
  PrintLn(peek64(p + 4096));
  return 0;
}'
printf '%s\n' "$VEC" > "$TMP/vec.lyx"
printf '%s\n' "$SKA" > "$TMP/ska.lyx"

lauf() {   # name quelle schalter erwartet
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$3" ] && args+=($3)
  if ! "$LYXC" "${args[@]}" "$TMP/$1.lyx" -o "$TMP/$1.bin" >"$TMP/$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/$1.err")"; return; fi
  got="$("$TMP/$1.bin" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$4 " ]; then ok "$1"; else no "$1" "got='$got' want='$4'"; fi
}
lauf vektor-heilt "$VEC" "--tmr-sweep=schleife --tmr-sweep-periode=1" 11
lauf vektor-ohne-schalter-bleibt "$VEC" "" 5
lauf skalar-heilt-wie-bisher "$SKA" "--tmr-sweep=schleife --tmr-sweep-periode=1" 11

# Erzeugnis: die Schleife ist wirklich vektorisiert (sonst waere der Test leer).
n=$(vek_zahl "$TMP/vec.lyx" 'paddb|vpaddb' --tmr-sweep=schleife --tmr-sweep-periode=1)
if [ "$n" -gt 0 ] 2>/dev/null; then ok "vektorbefehle-im-erzeugnis($n)"; else no "vektorbefehle-im-erzeugnis" "n=$n"; fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
