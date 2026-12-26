#!/usr/bin/env bash
# tests/num_grenzen_3658_test.sh — #3658: Grenzfaelle aller Verfahren. Je Fall
# der erwartete WERT, die Diagnose oder der definierte Abbruch.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"   # QEMU_ARM64, QEMU_RISCV64 (#2048)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

P24='precision, bits: 24'; P53='precision, bits: 53'; AD='adaptive, bits: 24, max_bits: 53'
fx() { echo "fixed, width: 32, frac: $1"; }

# NUM_ZIEL=arm64|riscv fuehrt dieselbe Tabelle auf dem IR-Weg unter qemu (#3659).
ZIEL="${NUM_ZIEL:-}"; ZF=(); RUN=()
case "$ZIEL" in
  arm64) ZF=(--target=arm64); RUN=("$QEMU_ARM64") ;;
  riscv) ZF=(--target=riscv); RUN=("$QEMU_RISCV64") ;;
esac

# fall <name> <profil> <toleranz> <parametertypen/-liste> <rumpf> <aufruf> <erwartung>
#   erwartung: =WERT | NUM00x | panic:TEXT
fall() {
  local name="$1" prof="$2" tol="$3" params="$4" rumpf="$5" call="$6" soll="$7" src="$TMP/f.lyx"
  rm -f "$TMP/b"
  { echo 'type K = int64 range -9..9;'
    echo 'type M = int64 range 16777216..16777218;'
    echo 'type G = int64 range 9007199254740990..9007199254740994;'
    echo "@accuracy($tol)"; echo "@numeric(mode: $prof)"
    echo "fn f($params): f64 { $rumpf }"
    case "$soll" in
      =*) echo "fn main(): int64 { if ($call == ${soll#=}) { return 42; } return 1; }" ;;
      *)  echo "fn main(): int64 { var w: f64 := $call; return 3; }" ;;
    esac; } > "$src"
  "$LYXC" "$src" --std-path="$ROOT" -o "$TMP/b" "${ZF[@]}" > "$TMP/log" 2>&1; local brc=$?
  case "$soll" in
    NUM*) if [ $brc -ne 0 ] && grep -qF "$soll" "$TMP/log" && [ ! -e "$TMP/b" ]; then ok
          else no "$name" "erwartet $soll: $(grep -m3 -i 'error\|NUM' "$TMP/log")"; fi ;;
    panic:*) if [ $brc -ne 0 ]; then no "$name" "Bau: $(grep -m3 -i error "$TMP/log")"; return; fi
          "${RUN[@]}" "$TMP/b" > "$TMP/o" 2>&1; local rc=$?
          if [ $rc -ne 3 ] && [ $rc -ne 0 ] && grep -qF "${soll#panic:}" "$TMP/o"; then ok; else no "$name" "rc=$rc $(cat "$TMP/o")"; fi ;;
    =*) if [ $brc -ne 0 ]; then no "$name" "Bau: $(grep -m3 -i error "$TMP/log")"; return; fi
          "${RUN[@]}" "$TMP/b" > "$TMP/o" 2>&1; local rc=$?
          if [ $rc -eq 42 ]; then ok; else no "$name" "rc=$rc $(cat "$TMP/o")"; fi ;;
  esac
}
R='abs: 0.0, rel: 0.001'; A='abs: 1.0'

# ── Halbwerte, positiv und negativ ──
H='var x: num := a as num; var v: num := 4; return (x / v) as f64;'
for t in "1 0.0" "3 1.0" "5 1.0" "-1 0.0" "-3 (0.0-1.0)" "-5 (0.0-1.0)"; do
  set -- $t; fall "fixed Halbwert Div $1/4" "$(fx 1)" "$A" "a: K" "$H" "f($1)" "=$2"; done
M='var x: num := a as num; var h: num := 2; var y: num := x / h; var z: num := 1; var u: num := z / h; return (y * u) as f64;'
for t in "1 0.0" "3 1.0" "-1 0.0" "-3 (0.0-1.0)"; do
  set -- $t; fall "fixed Halbwert Mul $1/2*1/2" "$(fx 1)" "$A" "a: K" "$M" "f($1)" "=$2"; done
# Eingaben muessen exakt sein (NUM002 oben 2^p): der Halbwert entsteht durch eine Addition.
S='var x: num := 16777216; var e: num := a as num; return (x + e) as f64;'
N='var x: num := 16777216; var e: num := a as num; return (-x - e) as f64;'
G53='var x: num := 9007199254740992; var e: num := a as num; return (x + e) as f64;'
fall "p24 Halbwert gerade"   "$P24" "$R" "a: K" "$S" "f(1)" "=16777216.0"
fall "p24 Halbwert auf"      "$P24" "$R" "a: K" "$S" "f(3)" "=16777220.0"
fall "p24 Halbwert negativ"  "$P24" "$R" "a: K" "$N" "f(1)" "=0.0-16777216.0"
fall "p24 Halbwert neg auf"  "$P24" "$R" "a: K" "$N" "f(3)" "=0.0-16777220.0"
fall "p53 Halbwert gerade"   "$P53" "$R" "a: K" "$G53" "f(1)" "=9007199254740992.0"
fall "p53 Halbwert auf"      "$P53" "$R" "a: K" "$G53" "f(3)" "=9007199254740996.0"
fall "p24 Eingabe > 2^24"    "$P24" "$R" "a: M" "$S" "f(16777216)" "NUM002"
fall "p53 Eingabe > 2^53"    "$P53" "$R" "a: G" "$G53" "f(9007199254740992)" "NUM002"
fall "adaptiv: weite Toleranz bleibt 24 Bit" "$AD" "$R" "a: K" "$S" "f(1)" "=16777216.0"
fall "adaptiv: enge Toleranz geht auf 53"    "$AD" "abs: 0.0, rel: 0.000000000001" "a: K" "$S" "f(1)" "=16777217.0"

# ── Division durch null ──
D='var x: num := 1; var y: num := a as num; return (x / y) as f64;'
# Die Analyse zaehlt den Fall als Abbruch; zur Laufzeit panic, kein Wert.
for p in "$P24" "$P53" "$(fx 16)" "$AD"; do
  fall "Divisor null ($p)" "$p" "$A" "a: K" "$D" "f(0)" "panic:Division durch null"
done

# ── Nennerintervall um null, Divisor nie null ──
I='var x: num := a as num; var h: num := 0.5; return (1 / (x + h)) as f64;'
fall "Nenner um null p53"      "$P53" "$R" "a: K" "$I" "f(0)"  "=2.0"
fall "Nenner um null p53 neg"  "$P53" "$R" "a: K" "$I" "f(-1)" "=0.0-2.0"
fall "Nenner um null adaptiv"  "$AD"  "$R" "a: K" "$I" "f(-1)" "=0.0-2.0"
fall "Nenner um null fixed"    "$(fx 16)" "$A" "a: K" "$I" "f(0)" "=2.0"

# ── Ausloeschung ──
C='var x: num := 10000000000000000; var y: num := (x + 1) - x; var z: num := a as num; return (y + z) as f64;'
fall "Ausloeschung p24"     "$P24" "abs: 0.5" "a: K" "$C" "f(0)" "NUM003"
fall "Ausloeschung p53"     "$P53" "abs: 0.5" "a: K" "$C" "f(0)" "NUM003"
fall "Ausloeschung adaptiv" "$AD"  "abs: 0.5" "a: K" "$C" "f(0)" "NUM003"
fall "Ausloeschung fixed"   "$(fx 0)" "abs: 0.5" "a: K" "$C" "f(0)" "NUM002"

# ── nicht endliche Eingaben ──
for p in "$P24" "$P53" "$(fx 16)" "$AD"; do
  fall "f64-Eingabe ($p)" "$p" "$A" "a: f64" 'var x: num := a as num; return x as f64;' "f(1.0 / 0.0)" "NUM004"
done

# ── Unterlauf ──
U='var x: num := 0.000000000000000000000000000001; var y: num := x * x; var z: num := a as num; return (y * z) as f64;'
fall "Unterlauf p24 rel"   "$P24" "$R" "a: K" "$U" "f(1)" "NUM003"
fall "Unterlauf p24 abs"   "$P24" "abs: 0.001" "a: K" "$U" "f(1)" "=0.0"
fall "Unterlauf fixed abs" "$(fx 16)" "abs: 0.001" "a: K" "$U" "f(1)" "=0.0"
fall "Unterlauf fixed rel" "$(fx 16)" "$R" "a: K" "$U" "f(1)" "NUM003"
# 1e-60 > 0 und im Rahmen von rel 0.001.
fall "Unterlauf adaptiv rel: 53 Bit traegt" "$AD" "$R" "a: K" "$U" \
  "(f(1) * 1.0e30 * 1.0e30 > 0.999 && f(1) * 1.0e30 * 1.0e30 < 1.001)" "=true"

# ── Ueberlauf nach Rundung ──
O='var x: num := 1.0e20; var z: num := a as num; return (x * x * z) as f64;'
fall "Ueberlauf p24" "$P24" "$R" "a: K" "$O" "f(1)" "NUM003"
fall "kein Ueberlauf p53" "$P53" "$R" "a: K" "$O" "(f(1) > 0.999e40 && f(1) < 1.001e40)" "=true"
fall "Ueberlauf adaptiv: Stufe 2" "$AD" "$R" "a: K" "$O" "(f(1) > 0.999e40 && f(1) < 1.001e40)" "=true"
F='var x: num := a as num; var y: num := 200; return (x * y * y) as f64;'
fall "int32-Ueberlauf fixed" "$(fx 16)" "$A" "a: K" "$F" "f(9)" "panic:Ueberlauf"
fall "Literal zu gross fixed" "$(fx 16)" "$A" "a: K" 'var x: num := 40000; var y: num := a as num; return (x + y) as f64;' "f(1)" "NUM002"
fall "Literal zu gross p24" "$P24" "$R" "a: K" 'var x: num := 1.0e39; var y: num := a as num; return (x + y) as f64;' "f(1)" "NUM002"

# ── Rueckgabebreite ──
for p in "$P24" "$P53" "$(fx 16)" "$AD"; do
  fall "Rueckgabe as f32 ($p)" "$p" "$A" "a: K" 'var x: num := a as num; return x as f32;' "f(1)" "NUM006"
done

# ── rein relativer Fehler um null ──
Z='var x: num := a as num; var d: num := 10; return (x / d) as f64;'
for p in "$P24" "$P53" "$(fx 16)" "$AD"; do
  fall "y=0 rein relativ ($p)" "$p" "rel: 0.5" "a: K" "$Z" "f(0)" "=0.0"
done
fall "y!=0 rein relativ, 24 Bit zu grob" "$P24" "rel: 0.000000000001" "a: K" "$Z" "f(1)" "NUM003"
fall "y!=0 rein relativ, adaptiv auf 53" "$AD" "rel: 0.000000000001" "a: K" "$Z" "f(1)" "=0.1"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
