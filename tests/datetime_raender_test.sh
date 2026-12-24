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

lauf "#3947: Rundlauf DatetimeFromYmd 1900-2100" \
'73414 0' "$KOPF"'
fn main(): int64 {
  var n: int64 := 0; var abw: int64 := 0; var y: int64 := 1900;
  while (y <= 2100) {
    var m: int64 := 1;
    while (m <= 12) {
      var d: int64 := 1;
      while (d <= DaysInMonth(y, m)) {
        var t: int64 := D(y, m, d);
        if (YearOf(t) != y || MonthOf(t) != m || DayOf(t) != d) { abw := abw + 1; }
        var e: int64 := t + 86399;
        if (YearOf(e) != y || MonthOf(e) != m || DayOf(e) != d) { abw := abw + 1; }
        n := n + 1; d := d + 1;
      }
      m := m + 1;
    }
    y := y + 1;
  }
  PrintInt(n); PrintStr(" "); PrintInt(abw); PrintStr("\n");
  return 0;
}'

# ── #3945 ─────────────────────────────────────────────────────────────────
P="$KOPF"'
fn iso(t: pchar): void { var r: int64 := alloc(8); var k: int64 := ParseIso(t, r); aus(k, peek64(r)); }
fn rfc(t: pchar): void { var r: int64 := alloc(8); var k: int64 := ParseRfc2822(t, r); aus(k, peek64(r)); }
fn flex(t: pchar): void { var r: int64 := alloc(8); var k: int64 := ParseFlexible(t, r); aus(k, peek64(r)); }
fn dat(t: pchar): void { var a: int64 := alloc(8); var b: int64 := alloc(8); var c: int64 := alloc(8); aus(ParseDate(t, a, b, c), peek64(a) * 10000 + peek64(b) * 100 + peek64(c)); }
fn zeit(t: pchar): void { var a: int64 := alloc(8); var b: int64 := alloc(8); var c: int64 := alloc(8); aus(ParseTime(t, a, b, c), peek64(a) * 10000 + peek64(b) * 100 + peek64(c)); }
fn aus(k: int64, v: int64): void { if (k == 1) { z(v); } else { PrintStr("F\n"); } }'

lauf "#3945: ParseIso mit Versatz, Kalender und Rest" \
'1704110400
1704103200
1704130200
1704103200
1704110400
1704110400
F
F
F
F
F
F
F
F
20240101
20240229
F
F
F
F
123000
F
F
F
123045' "$P"'
fn main(): int64 {
  iso("2024-01-01T12:00:00Z"c);
  iso("2024-01-01T12:00:00+02:00"c);
  iso("2024-01-01T12:00:00-0530"c);
  iso("2024-01-01T12:00:00.123456+02:00"c);
  iso("2024-01-01T12:00:00"c);
  iso("2024-01-01T12:00:00.5Z"c);
  iso("2024-01-01T12:00:00garbage"c);
  iso("2023-02-30T00:00:00Z"c);
  iso("20x4-01-01T00:00:00Z"c);
  iso("2024-0:-01T00:00:00Z"c);
  iso("2024-01-01T00:00:-1Z"c);
  iso("2024-01-01T12:00:00+2:00"c);
  iso("2024-01-01T12:00:00+02:00x"c);
  iso("2024-01-01T12:00:00."c);
  dat("2024-01-01T10"c);
  dat("2024-02-29"c);
  dat("2023-02-30"c);
  dat("2023-02-29"c);
  dat("abcd-01-01"c);
  dat("2024-01-011234"c);
  zeit("12:30"c);
  zeit("1x:30"c);
  zeit("12:30x"c);
  zeit("12:30:5"c);
  zeit("12:30:45"c);
  return 0;
}'

lauf "#3945: ParseRfc2822 und ParseFlexible" \
'1705347000
1705347000
1705357800
1705329000
1705329000
1705329000
1705329000
1704465000
1705329000
F
F
F
F
F
F
1723852800
1723903200
F
F
F
F
F' "$P"'
fn main(): int64 {
  rfc("Mon, 15 Jan 2024 14:30:00 -0500"c);
  rfc("Mon, 15 Jan 2024 14:30:00 EST"c);
  rfc("Mon, 15 Jan 2024 14:30:00 PST"c);
  rfc("Mon, 15 Jan 2024 14:30:00 +0000"c);
  rfc("Mon, 15 Jan 2024 14:30:00 GMT"c);
  rfc("Mon, 15 Jan 2024 14:30:00 +0000 (UTC)"c);
  rfc("Mon, 15 JAN 2024 14:30:00"c);
  rfc("Fri, 5 Jan 2024 14:30:00 +0000"c);
  rfc("Mon, 15 Jan 2024 14:30:00 UT"c);
  rfc("Thu, 15 Fxx 2024 14:30:00 +0000"c);
  rfc("Sat, 31 Feb 2024 14:30:00 +0000"c);
  rfc("Mon, 15 Jan 2024 14:30:00 XYZ"c);
  rfc("Mon, 15 Jan 2024 14:30:00 +00"c);
  rfc("Mon, 15 Jan 2024 14:30:00 +0000 junk"c);
  rfc("Mon, 1x Jan 2024 14:30:00 +0000"c);
  flex("17.08.2024"c);
  flex("17.08.2024 14:00"c);
  flex("31.02.2024"c);
  flex("17.08.2026 25:00"c);
  flex("17.08.2026 1x:00"c);
  flex("2023-02-30"c);
  flex("2024-01-01T12:00:00garbage"c);
  return 0;
}'

# ── #3946 ─────────────────────────────────────────────────────────────────
Z="$KOPF"'
fn main(): int64 {
  var o: pchar := alloc(64) as pchar;
  Format(0, "%Y-%m-%dT%H:%M:%S%z %Z"c, o); s(o);
  z(GetTimezoneOffset());
  return 0;
}'
for f in 'CET-1 3600' 'EST5 -18000' 'IST-5:30 19800' '<+0330>-3:30 12600' '<-03>3 -10800' '<+03 0' 'Europe/Berlin 0'; do
  tz="${f% *}"; off="${f##* }"
  lauf "#3946: TZ=$tz" "[1970-01-01T00:00:00+0000 UTC]
$off" "$Z" "$tz"
done

# ── #3997 ─────────────────────────────────────────────────────────────────
lauf "#3997: US- und suedamerikanische Zonenkuerzel" \
'-18000 -14400 -18000 -25200 -21600 -25200 -32400 -36000
-10800 -10800 -14400 -14400 -14400 -18000 -18000
3600 -28800 28800 46800
F F F' "$KOPF"'
fn k(c: pchar): void { if (ZoneCodeKnown(c)) { var t: TimeZone := ZoneByCode(c); PrintInt(t.offset_seconds); } else { PrintStr("F"); } }
fn w(c: pchar): void { k(c); PrintStr(" "); }
fn main(): int64 {
  w("EST"c); w("EDT"c); w("CDT"c); w("MST"c); w("MDT"c); w("PDT"c); w("AKST"c); k("HST"c); PrintStr("\n");
  w("BRT"c); w("ART"c); w("CLT"c); w("BOT"c); w("VET"c); w("COT"c); k("PET"c); PrintStr("\n");
  w("CET"c); w("PST"c); w("CST"c); k("NZDT"c); PrintStr("\n");
  w("ES"c); w("ESTX"c); k("XYZ"c); PrintStr("\n");
  return 0;
}'

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
