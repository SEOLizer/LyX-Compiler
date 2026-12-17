#!/usr/bin/env bash
# tests/stdlib_schreibpuffer_test.sh -- W029/W030-Bestandstreffer (#3437 Punkt 6).
#
# 1. IntToHex/IntToBin/IntToOct/IntToStrWithSeparator (std/conv.lyx) schrieben in
#    ein "..."-Literal. Zwei Aufrufe teilten sich den Puffer: IntToHex(255, 2)
#    gab nach dem zweiten Aufruf "01" statt "FF". Gemessen am Erzeugnis.
# 2. StringBuilder.AppendInt64 (src/std/string.lyx) negierte den kleinsten int64
#    mit `0 - val`; er blieb negativ, die Ziffernschleife lief nie, die Ausgabe
#    war nur "-". Gemessen am Erzeugnis.
# 3. LogI (std/android/log.lyx) schrieb das Präfix in ein "..."c-Literal.
#    Erwartet: "I/T: m" auf fd 2.
#
# Wirkung, nicht Vorhandensein: jede Ausgabe wird exakt verglichen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

prog() { # name, quelltext, erwartete ausgabe (stdout+stderr)
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >/dev/null 2>&1; then
    no "$1" "uebersetzt nicht"; return
  fi
  got="$(timeout 30 "$TMP/$1" 2>&1)"; rc=$?
  if [ "$rc" -ge 128 ]; then no "$1" "ABSTURZ (rc=$rc)"; return; fi
  if [ "$got" = "$3" ]; then ok "$1"; else no "$1" "'$got' erwartet '$3'"; fi
}

CONV='import std.conv;
import std.io;
fn main(): int64 {
  var a: pchar := IntToHex(255, 2);
  var b: pchar := IntToHex(1, 2);
  PrintStrLn(a);
  PrintStrLn(b);
  PrintStrLn(IntToBin(5, 4));
  PrintStrLn(IntToOct(8, 2));
  PrintStrLn(IntToStrWithSeparator(1234567, 44));
  return 0;
}'
prog conv_puffer "$CONV" "FF
01
0101
10
1,234,567"

SB='import src.std.string;
import src.std.io;
fn main(): int64 {
  var sb: int64 := StringBuilder.Create(0);
  sb.AppendInt64(0 - 9223372036854775807 - 1);
  PrintStrLn(sb.ToString());
  var sb2: int64 := StringBuilder.Create(0);
  sb2.AppendInt64(0 - 5);
  sb2.AppendInt64(42);
  PrintStrLn(sb2.ToString());
  return 0;
}'
prog sb_int64_min "$SB" "-9223372036854775808
-542"

LOG='import std.android.log;
fn main(): int64 {
  LogI("T", "m");
  return 0;
}'
prog log_praefix "$LOG" "I/T: m"

echo "stdlib_schreibpuffer: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
