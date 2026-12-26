#!/usr/bin/env bash
# tests/fp_mxcsr_2867_test.sh — std.cpu.fp: Rundungsmodus, FTZ/DAZ, Sticky-
# Flags und Sichern/Wiederherstellen auf dem MXCSR (#2867).
#
# Gemessen wird die WIRKUNG, nicht das Vorhandensein (#1829, #1827):
#   * Rundungsmodus: 1/3, 2/3 und 1/10 unter allen vier Modi. Die Bitmuster
#     werden gegen eine unabhaengige Referenz (Python, exakte Bruchrechnung)
#     verglichen. Zwei Modi muessen sich unterscheiden, sonst waere die API
#     wirkungslos und der Test gruen.
#   * FTZ/DAZ: ein Produkt, dessen Ergebnis subnormal ist, und eine
#     subnormale Eingabe -- jeweils MIT und OHNE Schalter gemessen, sonst
#     waere der Test auch von einer wirkungslosen Umsetzung erfuellt (#1823).
#   * Sticky-Flags: 1/3 setzt INEXACT, 1/4 (exakt) nicht, und
#     FpClearStatusFlags() loescht.
#   * Reichweite: eine @flight_crit-Funktion, die den Modus im Rumpf aendert,
#     hinterlaesst den Zustand des Aufrufers unveraendert (Epilog, fcMxSlot).
#   * Erzeugnis: die Befehle stmxcsr/ldmxcsr stehen nur im Programm mit
#     Aufrufen; ohne Aufruf nicht (beidseitig, #1823).
#   * Ziele ohne MXCSR brechen laut ab; lyxos liest ihn, schreibt ihn aber nicht.
#
# Laufzeitoperanden: die Werte kommen aus Variablen, die an Funktionen gehen.
# Ein Literal-Ausdruck wie 1.0/3.0 wuerde zur Uebersetzungszeit gefaltet und
# haette den Modus nie gesehen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Bitmuster der Konstanten, aus Python (keine Dezimal-Literale mit Exponent
# im Lyx-Quelltext, damit der Test nicht an der Literalform haengt).
python3 -I - > "$TMP/konst.txt" <<'PY'
import struct
from fractions import Fraction
import math
def bits(x): return struct.unpack('<q', struct.pack('<d', x))[0]
def nearest(q): return float(q)                  # Python rundet korrekt nach nearest-even
def down(q):
    f = float(q)
    return math.nextafter(f, -math.inf) if Fraction(f) > q else f
def up(q):
    f = float(q)
    return math.nextafter(f, math.inf) if Fraction(f) < q else f
def modes(q):
    return [bits(nearest(q)), bits(down(q)), bits(up(q)), bits(down(q))]  # zero == down fuer positive
for q in (Fraction(1,3), Fraction(2,3), Fraction(1,10)):
    for v in modes(q): print("R", v)
# Subnormal-Produkt 1e-160 * 1e-160 (IEEE, nearest) und 1e-320 als Bitmuster
p = 1e-160 * 1e-160
print("P", bits(p))
print("S", bits(1e-320))
print("T", bits(1e-320 * 1.0))
PY
R_LIST=$(awk '$1=="R"{print $2}' "$TMP/konst.txt")
P_BITS=$(awk '$1=="P"{print $2}' "$TMP/konst.txt")
S_BITS=$(awk '$1=="S"{print $2}' "$TMP/konst.txt")
TINY_A=$(python3 -I -c "import struct;print(struct.unpack('<q',struct.pack('<d',1e-160))[0])")
TINY_S=$S_BITS

cat > "$TMP/fp.lyx" <<LYX
import src.std.io;
import std.cpu.fp;
fn div(a: f64, b: f64): f64 { return a / b; }
fn mul(a: f64, b: f64): f64 { return a * b; }
fn bits(v: f64): int64 { var p: int64 := alloc(8); pokef64(p, v); var r: int64 := peek64(p); free(p, 8); return r; }
fn vonBits(b: int64): f64 { var p: int64 := alloc(8); poke64(p, b); var r: f64 := peekf64(p); free(p, 8); return r; }
// sema verlangt fuer Aufrufe unter @flight_crit eine Zusage in derselben Unit,
// darum wird mxcsr_set direkt gerufen (RC 1 | 3 = 3).
@flight_crit fn stoertModus(): int64 { mxcsr_set(mxcsr_get() | (3 << 13)); return 0; }
fn main(): int64 {
  var one: f64 := vonBits(4607182418800017408);
  var three: f64 := vonBits(4613937818241073152);
  var two: f64 := vonBits(4611686018427387904);
  var ten: f64 := vonBits(4621819117588971520);
  var four: f64 := vonBits(4616189618054758400);
  var m: int64 := 0;
  while (m < 4) { FpSetRoundingMode(m); PrintLn(bits(div(one, three))); m := m + 1; }
  m := 0;
  while (m < 4) { FpSetRoundingMode(m); PrintLn(bits(div(two, three))); m := m + 1; }
  m := 0;
  while (m < 4) { FpSetRoundingMode(m); PrintLn(bits(div(one, ten))); m := m + 1; }
  FpSetRoundingMode(0);
  FpClearStatusFlags();
  var q: f64 := div(one, three);
  PrintLn(FpStatusFlags());
  FpClearStatusFlags();
  PrintLn(FpStatusFlags());
  var q4: f64 := div(one, four);
  PrintLn(FpStatusFlags());
  FpClearStatusFlags();
  var ta: f64 := vonBits($TINY_A);
  FpSetFlushToZero(0);
  PrintLn(bits(mul(ta, ta)));
  FpSetFlushToZero(1);
  PrintLn(bits(mul(ta, ta)));
  FpSetFlushToZero(0);
  var sub: f64 := vonBits($TINY_S);
  FpSetDenormalsAreZero(0);
  PrintLn(bits(mul(sub, one)));
  FpSetDenormalsAreZero(1);
  PrintLn(bits(mul(sub, one)));
  FpSetDenormalsAreZero(0);
  FpSetRoundingMode(0);
  var sv: int64 := FpSave();
  FpSetRoundingMode(3);
  FpRestore(sv);
  PrintLn(FpRoundingMode());
  FpSetRoundingMode(1);
  var z: int64 := stoertModus();
  PrintLn(FpRoundingMode());
  FpSetRoundingMode(0);
  return 0;
}
LYX

# Erwartungen, in der Reihenfolge der PrintLn-Aufrufe.
EXPECT="$TMP/erwartet.txt"
{ echo "$R_LIST" | sed -n '1,4p'; echo "$R_LIST" | sed -n '5,8p'; echo "$R_LIST" | sed -n '9,12p';
  echo 32; echo 0; echo 0;
  echo "$P_BITS"; echo 0;
  echo "$TINY_S"; echo 0;
  echo 0; echo 1; } > "$EXPECT"

if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/fp.lyx" -o "$TMP/fp" >"$TMP/fp.log" 2>&1); then
  ( ulimit -c 0; "$TMP/fp" > "$TMP/fp.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/fp.out" "$EXPECT"; then
    ok "MXCSR-Wirkung: Rundung 1/3, 2/3, 1/10 je Modus, Sticky-Flags, FTZ/DAZ, Sichern, Epilog stimmen mit der Referenz ueberein"
  else
    no "MXCSR-Wirkung weicht ab (rc=$rc)"; paste -d'|' "$TMP/fp.out" "$EXPECT" | head -30
  fi
  # Wirkung in der Mitte: zwei Modi muessen sich wirklich unterscheiden.
  n_verschieden=$(sed -n '1,12p' "$EXPECT" | sort -u | wc -l)
  if [ "$n_verschieden" -ge 3 ]; then ok "Rundungsmodi wirken: $n_verschieden verschiedene Muster unter 4 Modi"; else no "Rundungsmodi wirken nicht"; fi
else
  no "fp-Programm uebersetzt nicht"; sed -n '1,6p' "$TMP/fp.log"
fi

# Erzeugnis, beidseitig. Gegenprobe ist ein Basisprogramm OHNE den Import:
# Der Import allein darf nichts hinzufuegen (keine Aufrufe, keine Befehle),
# Aufrufe muessen die Befehle hinzufuegen. Bytezaehlen gegen eine absolute
# Null waere hier falsch: das Laufzeitgeruest traegt zufaellig aehnliche Muster.
cat > "$TMP/basis.lyx" <<'LYX'
import src.std.io;
fn main(): int64 { PrintLn(1); return 0; }
LYX
cat > "$TMP/imp.lyx" <<'LYX'
import src.std.io;
import std.cpu.fp;
fn main(): int64 { PrintLn(1); return 0; }
LYX
cat > "$TMP/ziel.lyx" <<'LYX'
import src.std.io;
import std.cpu.fp;
fn main(): int64 { var r: int64 := FpRoundingMode(); PrintLn(r); return 0; }
LYX
for n in basis imp ziel; do
  ( cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/$n.lyx" -o "$TMP/$n" ) >"$TMP/$n.clog" 2>&1 || { no "Erzeugnis $n uebersetzt nicht"; sed -n 1,3p "$TMP/$n.clog"; }
done
cnt() { python3 -I -c "import sys;b=open(sys.argv[1],'rb').read();print(b.count(bytes.fromhex(sys.argv[2])))" "$1" "$2"; }
b_st=$(cnt "$TMP/basis" 0fae1c24); b_ld=$(cnt "$TMP/basis" 0fae1424)
i_st=$(cnt "$TMP/imp" 0fae1c24);   i_ld=$(cnt "$TMP/imp" 0fae1424)
z_st=$(cnt "$TMP/ziel" 0fae1c24);  z_ld=$(cnt "$TMP/ziel" 0fae1424)
# Lyx uebersetzt jede Funktion einer importierten Unit, auch ungenutzte: der
# Import bringt die Befehle also mit. Ohne Import duerfen sie NICHT stehen.
if [ "$b_st" -eq 0 ] && [ "$b_ld" -eq 0 ] && [ "$i_st" -ge 1 ] && [ "$i_ld" -ge 1 ]; then ok "ohne Import keine MXCSR-Befehle (0/0), mit Import die Unit-Funktionen (stmxcsr $i_st, ldmxcsr $i_ld)"; else no "MXCSR-Befehle ohne Import=$b_st/$b_ld, mit Import=$i_st/$i_ld"; fi
if [ "$z_st" -gt "$b_st" ] && [ "$z_ld" -ge "$b_ld" ]; then ok "mit Aufruf FpRoundingMode steht stmxcsr [rsp] im Erzeugnis (Basis $b_st, mit Aufruf $z_st)"; else no "Aufruf fuegt stmxcsr nicht hinzu (Basis $b_st, mit Aufruf $z_st)"; fi
fp_st=$(cnt "$TMP/fp" 0fae1c24); fp_ld=$(cnt "$TMP/fp" 0fae1424)
if [ "$fp_st" -ge 1 ] && [ "$fp_ld" -ge 1 ]; then ok "Testprogramm mit allen Aufrufen: stmxcsr $fp_st, ldmxcsr $fp_ld"; else no "Testprogramm ohne stmxcsr/ldmxcsr"; fi

# Ziele ohne MXCSR: laut, mit der ID im Wortlaut.
# lyxos ist x86-64 und liest den MXCSR (mxcsr_get, #3659: num prueft den
# Rundungsmodus); schreiben (789) ist dort nicht umgesetzt und muss abbrechen.
cat > "$TMP/set.lyx" <<'LYX'
fn main(): int64 { mxcsr_set(8064); return 0; }
LYX
cat > "$TMP/get.lyx" <<'LYX'
fn main(): int64 { if ((mxcsr_get() & 65472) == 8064) { return 42; } return 1; }
LYX
cat > "$TMP/null.lyx" <<'LYX'
fn main(): int64 { return 0; }
LYX
for z in "arm64 ziel 788" "riscv64 ziel 788" "lyxos set 789"; do
  read -r t q id <<<"$z"
  if (cd "$ROOT" && timeout 200 "$LYXC" --target=$t --std-path="$ROOT" "$TMP/$q.lyx" -o "$TMP/x_$t" >"$TMP/x_$t.log" 2>&1); then
    no "--target=$t uebersetzt den MXCSR-Zugriff still"
  elif grep -q "Builtin-ID $id" "$TMP/x_$t.log"; then
    ok "--target=$t bricht laut ab (Builtin-ID $id)"
  else
    no "--target=$t scheitert ohne die Meldung zur ID $id"
  fi
done

# Am Erzeugnis: stmxcsr [rsp-8] + mov eax,[rsp-8], beidseitig gegen ein Programm
# ohne Aufruf. Die Wirkung ueber den LBF-Lader (wie num_ir_3659): 42 nur, wenn
# der gelesene Wert die Vorgabe ist (Rundung zur naechsten, ohne FTZ/DAZ).
for n in get null; do
  ( cd "$ROOT" && timeout 200 "$LYXC" --target=lyxos --std-path="$ROOT" "$TMP/$n.lyx" -o "$TMP/$n.lbf" ) >"$TMP/$n.clog" 2>&1 || { no "lyxos: $n uebersetzt nicht"; sed -n 1,3p "$TMP/$n.clog"; }
done
g=$(cnt "$TMP/get.lbf" 0fae5c24f88b4424f8); o=$(cnt "$TMP/null.lbf" 0fae5c24f88b4424f8)
if [ "$g" -eq 1 ] && [ "$o" -eq 0 ]; then ok "--target=lyxos: mxcsr_get steht als stmxcsr im Erzeugnis (1), ohne Aufruf nicht (0)"; else no "--target=lyxos: stmxcsr mit Aufruf=$g, ohne=$o"; fi
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/get.lbf"c); return 111; }\n' "$TMP" > "$TMP/r.lyx"
( cd "$ROOT" && LYX_STD_PATH="$ROOT/std" timeout 200 "$LYXC" "$TMP/r.lyx" --std-path="$ROOT" -o "$TMP/r" ) >"$TMP/r.clog" 2>&1 || { no "LBF-Lader uebersetzt nicht"; sed -n 1,3p "$TMP/r.clog"; }
( ulimit -c 0; timeout 10 "$TMP/r" >/dev/null 2>&1 ); rc=$?
if [ "$rc" -eq 42 ]; then ok "--target=lyxos: mxcsr_get liefert die Vorgabe (LBF-Lader, rc 42)"; else no "--target=lyxos: mxcsr_get ueber den LBF-Lader rc=$rc statt 42"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
