#!/usr/bin/env bash
# tests/num_adaptive_3657_test.sh — #3657: adaptiv 24 -> 53, hoechstens zwei
# Versuche; gezaehlt ueber __lyx_num_zweit. degrees: genau 832 zweite Versuche.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
CSV="$ROOT/tests/data/num/degrees.csv"
bau() { "$LYXC" "$1" --std-path="$ROOT" -o "$2" "${@:3}" > "$TMP/log" 2>&1; }
fehlt() { grep -i error "$TMP/log" | head -3; }

sed -e 's/@PROFIL@/@numeric(mode: adaptive, bits: 24, max_bits: 53)/' -e 's/@M@/3/' -e 's/@E@/f[4]/' \
  "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/a.lyx"
python3 - "$TMP/a.lyx" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace('    if (degrees(f[0]) != soll) {', '''    var vor: int64 := __lyx_num_zweit;
    var w: f64 := degrees(f[0]);
    if (f[5] == 0) { soll := (f[6] as f64) / ((1 << f[7]) as f64); }
    if (__lyx_num_zweit - vor != 1 - f[5]) { zuordnung := zuordnung + 1; }
    if (w != soll) {''')
s = s.replace('  var falsch: int64 := 0;', '  var falsch: int64 := 0;\n  var zuordnung: int64 := 0;')
s = s.replace('PrintInt(falsch); PrintStrLn(""c);\n  return 0;',
  'PrintInt(falsch); PrintStr(" versuch2 "c); PrintInt(__lyx_num_zweit); PrintStr(" zuordnung "c); PrintInt(zuordnung); PrintStrLn(""c);\n  return 0;')
open(p, 'w').write(s)
PY
# 24-Bit-Wert, wo er besteht, sonst 53 Bit; zweiter Versuch genau dort.
for o in --no-opt -O1 -O3; do
  if bau "$TMP/a.lyx" "$TMP/a" "$o"; then
    out="$("$TMP/a" "$CSV")"
    [ "$out" = "zeilen 2001 falsch 0 versuch2 832 zuordnung 0" ] && ok "832 zweite Versuche ($o)" || no "degrees $o" "$out"
  else no "Bau $o" "$(fehlt)"; fi
done
bau "$TMP/a.lyx" "$TMP/a" --numeric-report && grep -qF "Stufen: 2" "$TMP/log" && ok "Bericht nennt zwei Stufen" || no "Bericht" "$(fehlt)"
bau "$TMP/a.lyx" "$TMP/a" --target=linux --numeric-mode=adaptive --numeric-precision=24 --numeric-max-precision=53 \
  && ok "Kommandozeilenprofil ueberstimmt Funktion nicht" || no "CLI" "$(fehlt)"

kopf='@accuracy(@T@)
@numeric(mode: adaptive, bits: 24, max_bits: 53)'
prog() { # <datei> <toleranz> <rumpf+main>
  { printf 'import std.io;\ntype Raw = int64 range 16777216..16777216;\ntype K = int64 range 0..3;\n%s\n' "${kopf/@T@/$2}"; printf '%s\n' "$3"; } > "$1"; }

# (x+1)-x mit x = 1e16: in keiner Stufe erfuellbar -- definiert beim Bau.
prog "$TMP/g.lyx" "abs: 0.5" 'fn f(a: K): f64 { var x: num := 10000000000000000; var y: num := (x + 1) - x; var z: num := a as num; return (y + z * 0) as f64; }
fn main(): int64 { return 0; }'
bau "$TMP/g.lyx" "$TMP/g"; grep -qF NUM003 "$TMP/log" && [ ! -e "$TMP/g" ] && ok "(x+1)-x mit 1e16: NUM003" || no "1e16" "$(head -5 "$TMP/log")"

# Stufe 1 teilt durch null ((2^24+1)-2^24 ist mit 24 Bit 0): kein Abbruch, Stufe 2 liefert 1.
prog "$TMP/n.lyx" "rel: 0.000001" 'fn f(a: Raw): f64 { var x: num := a as num; var y: num := (x + 1) - x; return (1 / y) as f64; }
fn main(): int64 { var w: f64 := f(16777216); if (w == 1.0 && __lyx_num_zweit == 1) { return 42; } PrintInt(__lyx_num_zweit); return 1; }'
if bau "$TMP/n.lyx" "$TMP/n"; then "$TMP/n" > "$TMP/o" 2>&1; rc=$?; [ $rc -eq 42 ] && ok "Divisor null in Stufe 1" || no "Divisor Stufe 1" "rc=$rc $(cat "$TMP/o")"; else no "Bau n" "$(fehlt)"; fi

# x/3 - x/3, rein relativ: y = 0, die Intervalle sind breit -- beide Stufen
# lehnen ab, nie eine ungepruefte Rueckgabe.
prog "$TMP/u.lyx" "rel: 0.001" 'fn f(a: K): f64 { var x: num := a as num; var d: num := 3; return (x / d - x / d) as f64; }
fn main(argc: int64, argv: pchar): int64 { var k: int64 := argc - 1; var w: f64 := f(k); PrintStr("zurueck "c); PrintInt(__lyx_num_zweit); PrintStrLn(""c); return 3; }'
if bau "$TMP/u.lyx" "$TMP/u"; then
  "$TMP/u" > "$TMP/o" 2>&1; rc=$?; [ $rc -eq 3 ] && grep -q "zurueck 0" "$TMP/o" && ok "x=0: exakt 0, Stufe 1" || no "x=0" "rc=$rc $(cat "$TMP/o")"
  "$TMP/u" a > "$TMP/o" 2>&1; rc=$?; [ $rc -ne 3 ] && grep -q NUM_ACCURACY_UNPROVEN "$TMP/o" && ! grep -q zurueck "$TMP/o" \
    && ok "x=1: panic NUM_ACCURACY_UNPROVEN" || no "unproven" "rc=$rc $(cat "$TMP/o")"
else no "Bau u" "$(fehlt)"; fi

# Unmaskierte Ausnahmen: Abbruch statt SIGFPE mitten im ersten Versuch.
prog "$TMP/m.lyx" "abs: 1.0" 'fn f(a: K): f64 { var x: num := a as num; return x as f64; }
fn main(): int64 { mxcsr_set(8064 - 512); var w: f64 := f(1); return 3; }'
if bau "$TMP/m.lyx" "$TMP/m"; then "$TMP/m" > "$TMP/o" 2>&1; rc=$?; [ $rc -ne 3 ] && grep -q MXCSR "$TMP/o" && ok "unmaskiert bricht ab" || no "MXCSR" "rc=$rc $(cat "$TMP/o")"; else no "Bau m" "$(fehlt)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
