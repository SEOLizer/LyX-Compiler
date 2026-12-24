#!/usr/bin/env bash
# tests/datetime_raender_test.sh — std.datetime/std.time: #3947, #3945, #3946, #3997
# Sollwerte: von Hand bzw. Kalender; Zeitstempel gegen Pythons datetime vorgerechnet.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf Name Erwartung Quelle [TZ]
lauf() {
  local name="$1" erwartet="$2" quelle="$3" tz="${4:-UTC0}"
  printf '%s\n' "$quelle" > "$TMP/t.lyx"
  if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" t.lyx -o t ) >"$TMP/c.log" 2>&1; then
    no "$name" "uebersetzt nicht: $(grep -m1 -iE 'sema error|codegen error|error' "$TMP/c.log")"; return
  fi
  local got; got="$(ulimit -v 3000000; TZ="$tz" timeout 60 "$TMP/t" 2>&1)"
  if [ "$got" = "$erwartet" ]; then ok "$name"; else
    no "$name" "erwartet [$(echo "$erwartet"|tr '\n' '|')], bekam [$(echo "$got"|tr '\n' '|')]"
  fi
}

KOPF='import std.io;
import std.datetime;
import std.time;
import std.alloc;
fn z(v: int64): void { PrintInt(v); PrintStr("\n"); }
fn s(v: pchar): void { PrintStr("["); PrintStr(v); PrintStr("]\n"); }
fn D(y: int64, m: int64, d: int64): int64 { return DatetimeFromYmd(y, m, d); }'

# ── #3947 ─────────────────────────────────────────────────────────────────
lauf "#3947: DiffMonths rueckwaerts, FromMilliseconds, DaysInMonth" \
'-1
1
0
-2
-1
-1
0
0
29
[in 1 second]' "$KOPF"'
fn main(): int64 {
  z(DiffMonths(D(2024,3,15), D(2024,1,20)));
  z(DiffMonths(D(2024,1,20), D(2024,3,15)));
  // Stichproben ueber Monatsenden: DiffMonths(a,b) == -DiffMonths(b,a)
  var abw: int64 := 0; var a: int64 := 0;
  while (a < 400) {
    var b: int64 := 0;
    while (b < 400) {
      var x: int64 := D(2023,12,1) + a * 86400 + a * 7;
      var y: int64 := D(2023,12,1) + b * 86400 + b * 13;
      if (DiffMonths(x, y) != 0 - DiffMonths(y, x)) { abw := abw + 1; }
      b := b + 3;
    }
    a := a + 3;
  }
  z(abw);
  z(FromMilliseconds(0-1500));
  z(FromMilliseconds(0-1000));
  z(UnixSecondsFromTimestamp(0-1));
  z(DaysInMonth(2024, 13));
  z(DaysInMonth(2024, 0));
  z(DaysInMonth(2024, 2));
  var o: pchar := alloc(64) as pchar;
  var i: int64 := 0;
  while (i < 5) {
    var vor: int64 := Now();
    FormatRelative(vor + 1, o);
    if (Now() == vor) { i := 100; }
    i := i + 1;
  }
  s(o);
  return 0;
}'

lauf "#3947: Formatfunktionen an den Raendern" \
'[] 0
[] 0
[] 0
[] 0
[] 0
[9999-01-02]
[+99:59]
[-2562047788015215h 30m 08s]
[-2562047788015215:30:08]
[-292277022657-01-27 08:29:52]
[292277026596-12-04 15:30:07]
[1969-12-31 23:59:59]' "$KOPF"'
fn l(o: pchar, n: int64): void { PrintStr("["); PrintStr(o); PrintStr("] "); PrintInt(n); PrintStr("\n"); }
fn main(): int64 {
  var o: pchar := alloc(256) as pchar;
  l(o, FormatDate(12345,1,2,o));
  l(o, FormatDate(0-5,1,2,o));
  l(o, FormatTime(123,4,5,o));
  l(o, FormatTimezoneOffset(360000,o));
  l(o, FormatTimezoneOffset(0-9223372036854775807-1,o));
  FormatDate(9999,1,2,o); s(o);
  FormatTimezoneOffset(359999,o); s(o);
  FormatDuration(0-9223372036854775807-1, o); s(o);
  FormatDurationShort(0-9223372036854775807-1, o); s(o);
  Format(0-9223372036854775807-1, "%Y-%m-%d %H:%M:%S"c, o); s(o);
  Format(9223372036854775807, "%Y-%m-%d %H:%M:%S"c, o); s(o);
  Format(0-1, "%Y-%m-%d %H:%M:%S"c, o); s(o);
  return 0;
}'

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
