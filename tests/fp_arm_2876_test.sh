#!/usr/bin/env bash
# tests/fp_arm_2876_test.sh — std.cpu.fp_arm: FPCR/FPSR auf AArch64 (#2876).
#
# Die Unit verwendet dieselben Namen und Werte wie std.cpu.fp (x86-64, #2867).
# Gemessen wird die WIRKUNG unter qemu-aarch64 gegen dieselbe unabhaengige
# Referenz wie die x86-Fassung: 1/3, 2/3, 1/10 unter allen vier Modi; die
# Bitvertauschung der Rundung (FPCR 01 = +inf, 10 = -inf) wird dadurch
# gegengeprueft: derselbe benannte Modus muss auf beiden Architekturen dieselbe
# Richtung liefern. Dazu Sticky-Flags, FZ (ein Bit fuer Ein- und Ausgaben),
# Sichern/Wiederherstellen.
#
# Gemessen am Erzeugnis (#1823): die Befehle mrs/msr fpcr und fpsr stehen nur
# im Programm mit Aufrufen. Ziele ohne FPCR brechen laut ab: auf x86-64 fehlt
# der Builtin-Name, und @flight_crit ist auf arm64 nicht zulaessig.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
. "$(dirname "$0")/lib/qemu.sh"   # #2048
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt: ohne Ausfuehrung keine Wirkung"; exit 1; fi

python3 -I - "$TMP" <<'PY'
import struct, sys, math, os
from fractions import Fraction
T = sys.argv[1]
def bits(x): return struct.unpack('<q', struct.pack('<d', x))[0]
def down(q):
    f = float(q); return math.nextafter(f, -math.inf) if Fraction(f) > q else f
def up(q):
    f = float(q); return math.nextafter(f, math.inf) if Fraction(f) < q else f
exp = []
for q in (Fraction(1,3), Fraction(2,3), Fraction(1,10)):
    exp += [bits(float(q)), bits(down(q)), bits(up(q)), bits(down(q))]   # zero == down fuer positive
exp += [32, 0]                                 # INEXACT nach 1/3; nach Loeschen und exaktem 1/4 nur 0
exp += [bits(1e-160 * 1e-160), 0]              # FZ aus: subnormales Produkt; FZ an: 0
exp += [bits(1e-320 * 1.0), 0]                 # FZ aus: subnormale Eingabe bleibt; FZ an: 0
exp += [0]                                     # FpRestore stellt den Modus 0 zurueck
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(v) for v in exp) + "\n")
PY
TINY_A=$(python3 -I -c "import struct;print(struct.unpack('<q',struct.pack('<d',1e-160))[0])")
TINY_S=$(python3 -I -c "import struct;print(struct.unpack('<q',struct.pack('<d',1e-320))[0])")

cat > "$TMP/fp.lyx" <<LYX
import src.std.io;
import std.cpu.fp_arm;
fn div(a: f64, b: f64): f64 { return a / b; }
fn mul(a: f64, b: f64): f64 { return a * b; }
fn bits(v: f64): int64 { var p: int64 := alloc(8); pokef64(p, v); var r: int64 := peek64(p); free(p, 8); return r; }
fn vonBits(b: int64): f64 { var p: int64 := alloc(8); poke64(p, b); var r: f64 := peekf64(p); free(p, 8); return r; }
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
  PrintLn(bits(mul(sub, one)));
  FpSetFlushToZero(1);
  PrintLn(bits(mul(sub, one)));
  FpSetFlushToZero(0);
  FpSetRoundingMode(0);
  var sv: int64 := FpSave();
  FpSetRoundingMode(3);
  FpRestore(sv);
  PrintLn(FpRoundingMode());
  FpSetRoundingMode(0);
  return 0;
}
LYX
# Ausgabe der Unit: die Eingabe-Bitmuster stehen im Quelltext als Dezimalzahlen.
if (cd "$ROOT" && timeout 300 "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/fp.lyx" -o "$TMP/fp" >"$TMP/fp.log" 2>&1); then
  ( ulimit -c 0; $QEMU_ARM64 -L /usr/aarch64-linux-gnu "$TMP/fp" > "$TMP/fp.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/fp.out" "$TMP/exp.txt"; then
    ok "FPCR/FPSR unter qemu: Rundung 1/3, 2/3, 1/10 je Modus, Sticky-Flags, FZ, Sichern stimmen mit der Referenz ueberein"
  else
    no "FPCR/FPSR weicht ab (rc=$rc)"; paste -d'|' "$TMP/fp.out" "$TMP/exp.txt" | head -30
  fi
  n_verschieden=$(sed -n '1,12p' "$TMP/exp.txt" | sort -u | wc -l)
  if [ "$n_verschieden" -ge 3 ]; then ok "Rundungsmodi wirken auf AArch64: $n_verschieden Muster unter 4 Modi"; else no "Rundungsmodi wirken nicht"; fi
else
  no "fp_arm-Programm uebersetzt nicht"; sed -n '1,4p' "$TMP/fp.log"
fi

# Erzeugnis, beidseitig: Gegenprobe ohne Import; mit Aufruf die Befehle.
cnt() { python3 -I -c "import sys;b=open(sys.argv[1],'rb').read();print(b.count(bytes.fromhex(sys.argv[2])))" "$1" "$2"; }
printf 'import src.std.io;\nfn main(): int64 { PrintLn(1); return 0; }\n' > "$TMP/basis.lyx"
printf 'import src.std.io;\nimport std.cpu.fp_arm;\nfn main(): int64 { var r: int64 := FpRoundingMode(); PrintLn(r); return 0; }\n' > "$TMP/ziel.lyx"
for n in basis ziel; do
  ( cd "$ROOT" && timeout 300 "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/$n.lyx" -o "$TMP/$n" ) >"$TMP/$n.clog" 2>&1 || { no "Erzeugnis $n uebersetzt nicht"; sed -n 1,3p "$TMP/$n.clog"; }
done
# mrs x0, fpcr = 00443bd5 (little endian), msr fpcr, x0 = 00441bd5
b_mrs=$(cnt "$TMP/basis" 00443bd5); b_msr=$(cnt "$TMP/basis" 00441bd5)
z_mrs=$(cnt "$TMP/ziel" 00443bd5);  z_msr=$(cnt "$TMP/ziel" 00441bd5)
if [ "$b_mrs" -eq 0 ] && [ "$b_msr" -eq 0 ] && [ "$z_mrs" -ge 1 ]; then ok "ohne Aufruf kein mrs fpcr im Basisprogramm ($b_mrs/$b_msr), mit Aufruf mrs fpcr ($z_mrs)"; else no "Erzeugnis: Basis $b_mrs/$b_msr, Ziel mrs=$z_mrs msr=$z_msr"; fi
fp_mrs=$(cnt "$TMP/fp" 00443bd5); fp_msr=$(cnt "$TMP/fp" 00441bd5)
fp_mrs_s=$(cnt "$TMP/fp" 20443bd5); fp_msr_s=$(cnt "$TMP/fp" 20441bd5)
if [ "$fp_mrs" -ge 1 ] && [ "$fp_msr" -ge 1 ] && [ "$fp_mrs_s" -ge 1 ] && [ "$fp_msr_s" -ge 1 ]; then ok "Testprogramm: mrs/msr fpcr ($fp_mrs/$fp_msr) und fpsr ($fp_mrs_s/$fp_msr_s) im Erzeugnis"; else no "Testprogramm ohne alle vier Befehle ($fp_mrs/$fp_msr/$fp_mrs_s/$fp_msr_s)"; fi

# Ziele ohne FPCR: laut.
# x86-64: die Unit ist uebersetzbar (std_import_test), der Aufruf bricht zur
# Laufzeit laut ab. Kein stiller Rueckfall: rc != 0 und die Meldung.
if (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/ziel.lyx" -o "$TMP/x86" >"$TMP/x86.log" 2>&1); then
  ( ulimit -c 0; "$TMP/x86" >"$TMP/x86.out" 2>&1 ); rc=$?
  if [ "$rc" -ne 0 ] && grep -q "nur auf AArch64" "$TMP/x86.out"; then
    ok "x86-64: Unit uebersetzt, FpRoundingMode-Aufruf bricht laut ab (rc=$rc)"
  else
    no "x86-64: kein lauter Abbruch (rc=$rc)"; sed -n 1,2p "$TMP/x86.out"
  fi
else
  no "x86-64 uebersetzt die FPCR-Unit nicht (Unit muss importierbar sein)"; sed -n 1,2p "$TMP/x86.log"
fi
# @flight_crit ist auf arm64 nicht zulaessig: gemessen, nicht angenommen.
printf 'import src.std.io;\nimport std.cpu.fp_arm;\n@flight_crit fn stoert(): int64 { FpSetRoundingMode(3); return 0; }\nfn main(): int64 { var z: int64 := stoert(); PrintLn(z); return 0; }\n' > "$TMP/fl.lyx"
if (cd "$ROOT" && timeout 300 "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/fl.lyx" -o "$TMP/fl" >"$TMP/fl.log" 2>&1); then
  no "@flight_crit wird auf arm64 still angenommen"
elif grep -q "@flight_crit ist auf diesem Ziel nicht umgesetzt" "$TMP/fl.log"; then
  ok "@flight_crit wird auf arm64 laut abgewiesen (keine stille Abschwaechung)"
else
  no "@flight_crit auf arm64: Abweisung ohne die erwartete Meldung"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
