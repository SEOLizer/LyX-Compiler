#!/usr/bin/env bash
# tests/num_fixed_3654_test.sh — #3654: fixed 32/F im x86-64-Schnellweg.
# Referenzwerte NUM-01, Halbwerte (zur geraden) fuer Division und Produkt,
# Ueberlaufpruefung unabhaengig von @overflow_check.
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
prog() { sed -e "s/@PROFIL@/@numeric(mode: fixed, width: 32, frac: $1)/" -e "s/@M@/$2/" -e "s/@E@/$3/" "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/f$1.lyx"; }

# Spalten: q19 = f[13], q21 = f[15].
for p in "19 13" "21 15"; do
  set -- $p; prog "$1" "$2" "$1"
  if bau "$TMP/f$1.lyx" "$TMP/f$1"; then
    out="$("$TMP/f$1" "$CSV")"; [ "$out" = "zeilen 2001 falsch 0" ] && ok "fixed$1: 2001 Werte bitgleich" || no "fixed$1" "$out"
  else no "Bau fixed$1" "$(grep -i error "$TMP/log" | head -3)"; fi
done
# 20 Bit hat keine Spalte: gegen die Toleranz messen.
printf '%s\n' 'type Raw = int64 range -1000..1000;' '@accuracy(abs: 0.000001)' '@numeric(mode: fixed, width: 32, frac: 20)' \
  'fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }' \
  'fn main(): int64 { var i: int64 := -1000; while (i <= 1000) { var d: f64 := degrees(i) - (i as f64) / 10.0; if (d > 0.000001 || d < -0.000001) { return 1; } i := i + 1; } return 42; }' > "$TMP/f20.lyx"
bau "$TMP/f20.lyx" "$TMP/f20" && { "$TMP/f20"; [ $? -eq 42 ] && ok "fixed20: alle in der Toleranz" || no "fixed20" "rc"; } || no "Bau fixed20" "$(grep -i error "$TMP/log" | head -3)"
# 16/18 abgelehnt, 22 passt nicht.
for p in "16 NUM003 1600" "18 NUM003 800"; do
  set -- $p; prog "$1" 13 "$1"; bau "$TMP/f$1.lyx" "$TMP/x$1"
  grep -qF "$2" "$TMP/log" && grep -qF "ausserhalb: $3 von 2001" "$TMP/log" && [ ! -e "$TMP/x$1" ] && ok "fixed$1 $2 $3" || no "fixed$1" "$(grep -v ^lyxc "$TMP/log" | head -6)"
done
prog 22 13 22; bau "$TMP/f22.lyx" "$TMP/x22"; grep -qF NUM002 "$TMP/log" && [ ! -e "$TMP/x22" ] && ok "fixed22 NUM002" || no "fixed22"

# Halbwerte: Division und Produkt, positiv und negativ. Ausgabe als Zehnfache.
cat > "$TMP/h.lyx" <<'EOL'
import std.io;
type Raw = int64 range -7..7;
@accuracy(abs: 1.0)
@numeric(mode: fixed, width: 32, frac: 0)
fn halb(raw: Raw): f64 { var x: num := raw as num; return (x / 2) as f64; }
@accuracy(abs: 1.0)
@numeric(mode: fixed, width: 32, frac: 0)
fn halbNeg(raw: Raw): f64 { var x: num := raw as num; return (x / -2) as f64; }
@accuracy(abs: 1.0)
@numeric(mode: fixed, width: 32, frac: 1)
fn viertel(raw: Raw): f64 { var x: num := raw as num; var h: num := 0.5; return (x * h * h) as f64; }
fn p(v: f64) { PrintInt((v * 10.0) as int64); PrintStr(" "c); }
fn main(): int64 {
  p(halb(-5)); p(halb(-3)); p(halb(3)); p(halb(5)); PrintStr("| "c);
  p(halbNeg(-5)); p(halbNeg(-3)); p(halbNeg(3)); p(halbNeg(5)); PrintStr("| "c);
  p(viertel(-7)); p(viertel(-5)); p(viertel(5)); p(viertel(7)); PrintStrLn(""c);
  return 0;
}
EOL
if bau "$TMP/h.lyx" "$TMP/h"; then
  out="$("$TMP/h")"; soll="-20 -20 20 20 | 20 20 -20 -20 | -20 -10 10 20 "
  [ "$out" = "$soll" ] && ok "Halbwerte zur geraden" || no "Halbwerte" "'$out' statt '$soll'"
else no "Bau Halbwerte" "$(grep -i error "$TMP/log" | head -3)"; fi

# Ueberlauf bricht ab, auch mit @overflow_check(false); Divisor null ebenso.
cat > "$TMP/u.lyx" <<'EOL'
type Raw = int64 range 0..2000000000;
@overflow_check(false)
@accuracy(abs: 1.0)
@numeric(mode: fixed, width: 32, frac: 0)
fn dop(raw: Raw): f64 { var x: num := raw as num; return (x + x) as f64; }
@overflow_check(false)
@accuracy(abs: 1.0)
@numeric(mode: fixed, width: 32, frac: 0)
fn quad(raw: Raw): f64 { var x: num := raw as num; return (x * x) as f64; }
type D = int64 range -1..1;
@accuracy(abs: 1.0)
@numeric(mode: fixed, width: 32, frac: 4)
fn kehr(raw: D): f64 { var x: num := 1; return (x / raw as num) as f64; }
fn main(argc: int64, argv: pchar): int64 {
  var w: int64 := peek8(peek64(argv + 8)) - 48;
  if (w == 1) { if (dop(1000) != 2000.0) { return 1; } return 3; }
  if (w == 2) { var a: f64 := dop(2000000000); return 3; }
  if (w == 3) { var b: f64 := quad(100000); return 3; }
  if (w == 4) { var c: f64 := kehr(0); return 3; }
  return 9;
}
EOL
if bau "$TMP/u.lyx" "$TMP/u"; then
  "$TMP/u" 1; [ $? -eq 3 ] && ok "ohne Ueberlauf" || no "ohne Ueberlauf" rc
  for p in "2 Ueberlauf Addition" "3 Ueberlauf Produkt" "4 null Divisor"; do
    set -- $p; "$TMP/u" "$1" > "$TMP/o" 2>&1; rc=$?
    [ $rc -ne 3 ] && grep -q "$2" "$TMP/o" && ok "bricht ab: $3" || no "$3" "rc=$rc $(cat "$TMP/o")"
  done
else no "Bau Ueberlauf" "$(grep -i error "$TMP/log" | head -3)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
