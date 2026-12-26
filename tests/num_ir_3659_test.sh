#!/usr/bin/env bash
# tests/num_ir_3659_test.sh — #3659: num auf dem IR-Weg. degrees (2001 Werte)
# und die Grenzfalltabelle auf arm64 und riscv unter qemu; lyxos ueber den
# lokalen LBF-Lader (nur ohne Felder: der Lader kann nicht allozieren, darum
# adaptive dort nur gebaut).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"   # QEMU_ARM64, QEMU_RISCV64 (#2048)
[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "SKIP: qemu fuer arm64/riscv64 fehlt"; exit 77; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
CSV="$ROOT/tests/data/num/degrees.csv"
bau() { "$LYXC" "$1" --std-path="$ROOT" -o "$2" "${@:3}" > "$TMP/log" 2>&1; }
fehlt() { grep -i error "$TMP/log" | head -3; }

gen() { # <profil> <m> <e> <datei>
  sed -e "s/@PROFIL@/@numeric(mode: $1)/" -e "s/@M@/$2/" -e "s/@E@/$3/" -e 's/abs: 0.000001, rel: 0.0/abs: 0.001/' \
    "$ROOT/tests/num_degrees_lauf.lyx.in" > "$4"; }
gen 'precision, bits: 53' 6 'f[7]' "$TMP/p53.lyx"
gen 'precision, bits: 24' 3 'f[4]' "$TMP/p24.lyx"
gen 'fixed, width: 32, frac: 19' 13 19 "$TMP/fx.lyx"
sed -e 's/@PROFIL@/@numeric(mode: adaptive, bits: 24, max_bits: 53)/' -e 's/@M@/3/' -e 's/@E@/f[4]/' \
  "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/ad.lyx"
python3 - "$TMP/ad.lyx" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace('    if (degrees(f[0]) != soll) {', '''    var vor: int64 := __lyx_num_zweit;
    var w: f64 := degrees(f[0]);
    if (f[5] == 0) { soll := (f[6] as f64) / ((1 << f[7]) as f64); }
    if (__lyx_num_zweit - vor != 1 - f[5]) { falsch := falsch + 1000000; }
    if (w != soll) {''')
s = s.replace('PrintInt(falsch); PrintStrLn(""c);\n  return 0;', 'PrintInt(falsch); PrintStr(" versuch2 "c); PrintInt(__lyx_num_zweit); PrintStrLn(""c);\n  return 0;')
open(p, 'w').write(s)
PY
for z in "arm64 $QEMU_ARM64" "riscv $QEMU_RISCV64"; do
  set -- $z
  for v in p53 p24 fx ad; do
    soll="zeilen 2001 falsch 0"; [ $v = ad ] && soll="$soll versuch2 832"
    for o in --no-opt -O3; do
      if bau "$TMP/$v.lyx" "$TMP/b" --target=$1 $o; then
        out="$($2 "$TMP/b" "$CSV" 2>&1)"; [ "$out" = "$soll" ] && ok "$1 $v $o" || no "$1 $v $o" "$(echo "$out" | head -3)"
      else no "$1 Bau $v $o" "$(fehlt)"; fi
    done
  done
  if NUM_ZIEL=$1 LYXC="$LYXC" bash "$ROOT/tests/num_grenzen_3658_test.sh" > "$TMP/g" 2>&1; then ok "$1 Grenzfaelle"
  else no "$1 Grenzfaelle" "$(tail -5 "$TMP/g")"; fi
  bau "$TMP/p53.lyx" "$TMP/b" --target=$1 --numeric-report && grep -qF "Ziel: linux-" "$TMP/log" && ! grep -qF "Ziel: linux-x86_64" "$TMP/log" \
    && ok "$1 Bericht nennt das Ziel" || no "$1 Bericht" "$(grep Ziel "$TMP/log")"
done

# arm64: verstellter FPCR (Runden nach unten, FZ) -> Abbruch, nie ein ungeprueter Wert.
for p in "8388608 1 Rundung" "16777216 1 FZ" "0 0 Vorgabe"; do
  set -- $p
  cat > "$TMP/m.lyx" <<EOL
@accuracy(abs: 1.0)
@numeric(mode: precision, bits: 53)
fn f(a: int8): f64 { var x: num := a as num; return x as f64; }
fn main(): int64 { fpcr_set($1); var y: f64 := f(1); return 3; }
EOL
  if bau "$TMP/m.lyx" "$TMP/m" --target=arm64; then
    "$QEMU_ARM64" "$TMP/m" > "$TMP/o" 2>&1; rc=$?
    if [ $2 = 1 ]; then [ $rc -ne 3 ] && grep -q FPCR "$TMP/o" && ok "FPCR $3 bricht ab" || no "FPCR $3" "rc=$rc"
    else [ $rc -eq 3 ] && ok "FPCR $3 laeuft" || no "FPCR $3" "rc=$rc $(cat "$TMP/o")"; fi
  else no "Bau FPCR" "$(fehlt)"; fi
done

# adaptive mit mehr als sechs Parametern: auf dem IR-Weg NUM005 (x86 traegt acht).
P='a: int8, b: int8, c: int8, d: int8, e: int8, f: int8, g: int8'
printf '%s\n' '@accuracy(abs: 1.0)' '@numeric(mode: adaptive, bits: 24, max_bits: 53)' \
  "fn f7($P): f64 { var x: num := a as num; return x as f64; }" 'fn main(): int64 { return 0; }' > "$TMP/s.lyx"
bau "$TMP/s.lyx" "$TMP/b" --target=arm64; grep -qF NUM005 "$TMP/log" && ok "sieben Parameter arm64: NUM005" || no "sieben Parameter" "$(fehlt)"
bau "$TMP/s.lyx" "$TMP/b" && ok "sieben Parameter x86" || no "sieben Parameter x86" "$(fehlt)"

# Bereichstyp-Parameter: der Nachweis gilt nur im Bereich, also Abbruch auch auf
# dem IR-Weg. Und adaptiv mit Eingabe > 2^24: die erste Stufe rundet sie.
printf '%s\n' 'type R = int64 range -2..2;' '@accuracy(abs: 1.0)' '@numeric(mode: precision, bits: 53)' \
  'fn f(a: R): f64 { var x: num := a as num; return x as f64; }' \
  'fn main(argc: int64, argv: pchar): int64 { var y: f64 := f(argc + 6); return 3; }' > "$TMP/rg.lyx"
printf '%s\n' 'import std.io;' 'type R = int64 range 16777217..16777217;' '@accuracy(rel: 0.001)' '@numeric(mode: adaptive, bits: 24, max_bits: 53)' \
  'fn f(a: R): f64 { var x: num := a as num; var e: num := 1; return (x + e) as f64; }' \
  'fn main(): int64 { PrintInt(f(16777217) as int64); PrintStrLn(""c); return 0; }' > "$TMP/h.lyx"
printf '%s\n' 'type K = int64 range -9..9;' '@accuracy(rel: 0.000000000001)' '@numeric(mode: adaptive, bits: 24, max_bits: 53)' \
  'fn f(a: K): f64 { var x: num := a as num; var d: num := 10; return (x / d) as f64; }' \
  'fn main(): int64 { var i: int64 := 0; var s: f64 := 0.0; while (i < 50000) { s := s + f(1); i := i + 1; } return 0; }' > "$TMP/mem.lyx"
for z in "linux env" "arm64 $QEMU_ARM64" "riscv $QEMU_RISCV64"; do
  set -- $z
  if bau "$TMP/rg.lyx" "$TMP/b" --target=$1; then $2 "$TMP/b" > "$TMP/o" 2>&1; rc=$?
    [ $rc -ne 3 ] && grep -q Bereichstyp "$TMP/o" && ok "$1 Bereichspruefung" || no "$1 Bereich" "rc=$rc"
  else no "$1 Bau Bereich" "$(fehlt)"; fi
  if bau "$TMP/h.lyx" "$TMP/b" --target=$1; then out="$($2 "$TMP/b")"; [ "$out" = 16777216 ] && ok "$1 24-Bit-Eingabe" || no "$1 24-Bit-Eingabe" "$out"
  else no "$1 Bau h" "$(fehlt)"; fi
  # Kein Speicherwachstum: 50000 zweite Versuche (leer < 10 MB, mit Leck > 12 MB).
  if bau "$TMP/mem.lyx" "$TMP/b" --target=$1; then kb=$( { /usr/bin/time -f %M $2 "$TMP/b" >/dev/null; } 2>&1 | tail -1)
    [ "$kb" -lt 12000 ] && ok "$1 kein Leck" || no "$1 Leck" "${kb} kB"
  else no "$1 Bau mem" "$(fehlt)"; fi
done

# Die Laufzeit wird auch mit Leerraum und Kommentaren erkannt.
printf '%s\n' '@accuracy (abs: 1.0)' '@numeric' '/* x) */ // y)' ' (mode: adaptive, bits: 24, max_bits: 53)' \
  'fn f(a: int8): f64 { var x: num := a as num; return x as f64; }' 'fn main(): int64 { if (f(3) == 3.0) { return 42; } return 1; }' > "$TMP/v.lyx"
if bau "$TMP/v.lyx" "$TMP/v"; then "$TMP/v"; [ $? -eq 42 ] && ok "Schreibweise mit Kommentaren" || no "Schreibweise" rc; else no "Schreibweise" "$(fehlt)"; fi

# Andere Ziele lehnen weiter ab.
bau "$TMP/p53.lyx" "$TMP/b" --target=wasm32; grep -qF NUM005 "$TMP/log" && ok "wasm32 NUM005" || no "wasm32" "$(fehlt)"

# lyxos: Werte ueber den LBF-Lader (precision 53/24, fixed), adaptive am Erzeugnis.
lbf() { # <profil> <toleranz> <vergleich>
  printf '%s\n' 'type K = int64 range -9..9;' "@accuracy($2)" "@numeric(mode: $1)" \
    'fn f(a: K): f64 { var x: num := a as num; var d: num := 10; return (x / d) as f64; }' \
    "fn main(): int64 { if ($3) { return 42; } return 1; }" > "$TMP/l.lyx"
  bau "$TMP/l.lyx" "$TMP/l.lbf" --target=lyxos; }
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/l.lbf"c); return 111; }\n' "$TMP" > "$TMP/r.lyx"
LYX_STD_PATH="$ROOT/std" "$LYXC" "$TMP/r.lyx" --std-path="$ROOT" -o "$TMP/r" > "$TMP/log" 2>&1 || no "Lader" "$(fehlt)"
for t in "precision, bits: 53|abs: 0.001|f(1) == 0.1" "precision, bits: 24|abs: 0.001|f(1) == 0.100000001490116119384765625" \
         "fixed, width: 32, frac: 16|abs: 0.001|f(1) == 0.100006103515625" "precision, bits: 53|abs: 0.001|f(3) == 0.3"; do
  IFS='|' read -r p tol c <<<"$t"
  if lbf "$p" "$tol" "$c"; then timeout 10 "$TMP/r" >/dev/null 2>&1; rc=$?; [ $rc -eq 42 ] && ok "lyxos $p: $c" || no "lyxos $p" "rc=$rc"
  else no "lyxos Bau $p" "$(fehlt)"; fi
done
lbf 'adaptive, bits: 24, max_bits: 53' 'abs: 0.001' 'f(1) == 0.1' && [ "$(head -c4 "$TMP/l.lbf" | od -An -c | tr -d ' ')" != "" ] \
  && ok "lyxos adaptive baut" || no "lyxos adaptive" "$(fehlt)"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
