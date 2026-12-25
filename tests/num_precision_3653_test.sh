#!/usr/bin/env bash
# tests/num_precision_3653_test.sh — #3653: precision 53 im x86-64-Schnellweg.
# Alle 2001 Werte bitgleich zur Referenz NUM-01, Operationsfolge wie in der
# Beschreibung, keine Umformung, Laufzeitpruefungen.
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
prog() { sed -e "s/@PROFIL@/$1/" -e "s/@M@/$2/" -e "s/@E@/$3/" "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/$4.lyx"; }

# Spalten: m53 = f[6], e53 = f[7].
prog '@numeric(mode: precision, bits: 53)' 6 'f[7]' p53
for o in --no-opt -O1 -O3; do
  if bau "$TMP/p53.lyx" "$TMP/p53" "$o"; then
    out="$("$TMP/p53" "$CSV")"
    [ "$out" = "zeilen 2001 falsch 0" ] && ok "2001 Werte bitgleich ($o)" || no "Werte $o" "$out"
  else no "Bau $o" "$(grep -i error "$TMP/log" | head -3)"; fi
done
bau "$TMP/p53.lyx" "$TMP/r" --numeric-report && grep -qF "Nachweisweg: erschoepfend, 2001 Eingaben" "$TMP/log" \
  && ok "Bericht nennt den Nachweis" || no "Bericht" "$(head -20 "$TMP/log")"

# Operationsfolge: Eingabewandlung, Konstante 10.0, genau EINE Division.
printf '%s\n' 'type Raw = int64 range -1000..1000;' '@accuracy(abs: 0.000001)' '@numeric(mode: precision, bits: 53)' \
  'fn degrees(raw: Raw): f64 { var x: num := raw as num; var d: num := 10; return (x / d) as f64; }' \
  'fn main(): int64 { if (degrees(999) == 99.9) { return 42; } return 1; }' > "$TMP/c.lyx"
if bau "$TMP/c.lyx" "$TMP/c" --emit-asm; then
  "$TMP/c"; [ $? -eq 42 ] && ok "konstantes Argument" || no "konstantes Argument" "rc"
  asm="$TMP/c.s"; [ -f "$asm" ] || asm="$TMP/c.asm"; [ -f "$asm" ] || asm="$TMP/log"
  cp "$asm" "$TMP/asm"
  rumpf="$(awk '/^degrees:|<degrees>/{an=1} /^main:|<main>/{an=0} an' "$TMP/asm")"
  n() { printf '%s\n' "$rumpf" | grep -ciw "$1"; }
  if [ -n "$rumpf" ] && [ "$(n cvtsi2sd)" = 1 ] && [ "$(n divsd)" = 1 ] && [ "$(n mulsd)" = 0 ] && [ "$(n addsd)" = 0 ] \
     && [ "$(n stmxcsr)" = 1 ] && printf '%s\n' "$rumpf" | grep -qi '0x4024000000000000'; then ok "Operationsfolge"
  else no "Operationsfolge" "$(printf '%s\n' "$rumpf" | head -60)"; fi
else no "Bau Konstante" "$(grep -i error "$TMP/log" | head -3)"; fi

# Rundung je Operation einmal: (1e16 + 1) + 1 bleibt 1e16 (keine Umordnung/Faltung).
cat > "$TMP/r.lyx" <<'EOL'
type Raw = int64 range 0..1;
@accuracy(rel: 0.001)
@numeric(mode: precision, bits: 53)
fn f(raw: Raw): f64 { var x: num := 10000000000000000; var y: num := (x + raw as num) + raw as num; return y as f64; }
fn main(): int64 { if (f(1) == 10000000000000000.0) { return 42; } return 1; }
EOL
bau "$TMP/r.lyx" "$TMP/rr" -O3 && { "$TMP/rr"; [ $? -eq 42 ] && ok "keine Umordnung" || no "keine Umordnung" rc; } || no "Bau r" "$(grep -i error "$TMP/log" | head -3)"

# Laufzeitpruefungen: Bereich am Parameter, Divisor null.
printf '%s\n' 'type Raw = int64 range -2..2;' '@accuracy(abs: 1.0)' '@numeric(mode: precision, bits: 53)' \
  'fn f(raw: Raw): f64 { var x: num := 1; return (x / raw as num) as f64; }' \
  'fn main(argc: int64, argv: pchar): int64 { var r: int64 := argc - 1; if (argc > 3) { r := 7; } var y: f64 := f(r); return 3; }' > "$TMP/z.lyx"
if bau "$TMP/z.lyx" "$TMP/z"; then
  "$TMP/z" > "$TMP/o" 2>&1; rc=$?; [ $rc -ne 3 ] && grep -q "Division durch null" "$TMP/o" && ok "Divisor null bricht ab" || no "Divisor null" "rc=$rc $(cat "$TMP/o")"
  "$TMP/z" a > "$TMP/o" 2>&1; [ $? -eq 3 ] && ok "Divisor 1 laeuft" || no "Divisor 1" "$(cat "$TMP/o")"
  "$TMP/z" a b c > "$TMP/o" 2>&1; rc=$?; [ $rc -ne 3 ] && grep -q "Bereichstyp" "$TMP/o" && ok "Bereichspruefung greift" || no "Bereich" "rc=$rc $(cat "$TMP/o")"
else no "Bau z" "$(grep -i error "$TMP/log" | head -3)"; fi

# MXCSR verstellt (RC=abwaerts, FTZ, DAZ): Abbruch statt ungepruefter Wert.
for p in "16256 1 Rundung-abwaerts" "40832 1 FTZ" "8128 1 DAZ" "8064 0 Vorgabe"; do
  set -- $p
  cat > "$TMP/m.lyx" <<EOL
@accuracy(abs: 1.0)
@numeric(mode: precision, bits: 53)
fn f(a: int8): f64 { var x: num := a as num; return x as f64; }
fn main(): int64 { mxcsr_set($1); var y: f64 := f(1); return 3; }
EOL
  if bau "$TMP/m.lyx" "$TMP/m"; then
    "$TMP/m" > "$TMP/o" 2>&1; rc=$?
    if [ $2 = 1 ]; then [ $rc -ne 3 ] && grep -q MXCSR "$TMP/o" && ok "MXCSR $3 bricht ab" || no "MXCSR $3" "rc=$rc"
    else [ $rc -eq 3 ] && ok "MXCSR $3 laeuft" || no "MXCSR $3" "rc=$rc $(cat "$TMP/o")"; fi
  else no "Bau MXCSR" "$(grep -i error "$TMP/log" | head -3)"; fi
done

# Andere Profile bleiben NUM005.
prog '@numeric(mode: precision, bits: 24)' 3 'f[4]' p24; bau "$TMP/p24.lyx" "$TMP/x"; grep -qF NUM003 "$TMP/log" && ok "p24 weiter abgewiesen" || no "p24"
printf '%s\n' '@accuracy(abs: 0.01)' '@numeric(mode: adaptive, bits: 24, max_bits: 53)' 'fn f(a: int8): f64 { var x: num := a as num; return x as f64; }' 'fn main(): int64 { return 0; }' > "$TMP/a.lyx"
bau "$TMP/a.lyx" "$TMP/x"; grep -qF NUM005 "$TMP/log" && ok "adaptive NUM005" || no "adaptive"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
