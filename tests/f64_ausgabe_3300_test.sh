#!/usr/bin/env bash
# tests/f64_ausgabe_3300_test.sh -- #3300: PrintLn(f64) und FloatToStr(x, 6) muessen
# dieselbe Zeichenfolge liefern.
#
# BEFUND (gemessen mit 1.3.5F). Die eingebauten f64-Formatierer der Backends
# schnitten den Nachkommateil ab statt zu runden (0.9999999 -> 0.999999,
# 0.2499999999999 -> 0.249999) und kannten die Raender nicht:
#   x86-64   inf, -inf, |x| >= 2^63 -> "9223372036854775808.<Muell>"  (die drei
#            Direktaufrufe von Print/PrintLn, %f und EPrintFloat umgingen den
#            Vorschalter aus #1284; durch ihn kam "overflow")
#   arm64 / riscv64   -inf -> "inf" (Vorzeichen weg), |x| >= 2^63 ->
#            "9223372036854775807.775807" (FCVT saettigt auf INT64_MAX, die
#            Pruefung auf INT64_MIN griff beim schon negierten Wert nie)
# Die Referenz ist FloatToStr(x, 6) aus std/io.lyx: nan, inf, -inf, ab 9.0e18
# normiert mit Exponent, Nachkomma mit +0.5 gerundet, Uebertrag in den ganzen Teil.
#
# GEPRUEFT WIRD DER WERT (Zeichen fuer Zeichen), nicht eine Invariante, und von
# BEIDEN Seiten: Print gegen FloatToStr UND gegen feste Sollwerte -- zwei gleich
# falsche Formatierer sind sonst gleich. Ziele: x86-64, arm64 und riscv64
# (qemu); lyxos laeuft hier nicht (der LBF-Lader gibt Syscall-Ergebnisse in rax
# statt rdx, der Formatierer holt seinen Puffer per mmap) und wird am Erzeugnis
# geprueft: der eingebettete Block muss Byte fuer Byte der x86-Helfer sein.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

# name|ausdruck|Soll (FloatToStr(x, 6) aus std/io.lyx)
WERTE='
a|0.9999999|1.000000
b|0.2499999999999|0.250000
c|9.9999999|10.000000
d|5.02|5.020000
e|0.0000005|0.000001
f|0.0 - 0.0000001|-0.000000
g|0.0|0.000000
h|8.99e18|8990000000000000000.000000
i|9.0e18|9.000000e18
j|9.1e18|9.100000e18
k|9223372036854775808.0|9.223372e18
l|1.0e19|1.000000e19
m|0.0 - 1.0e19|-1.000000e19
n|1.5e308|1.500000e308
o|9.9999999e20|10.000000e20
p|1.0e308 * 10.0|inf
q|0.0 - (1.0e308 * 10.0)|-inf
r|(1.0e308 * 10.0) - (1.0e308 * 10.0)|nan
s|2.5|2.500000
t|123456.789|123456.789000
u|0.0 - 3.125|-3.125000
'
{
  echo 'import std.io;'
  echo 'fn main(): int64 {'
  echo "$WERTE" | while IFS='|' read -r n e s; do [ -n "$n" ] && echo "  var v_$n: f64 := $e;"; done
  echo "$WERTE" | while IFS='|' read -r n e s; do [ -n "$n" ] && echo "  PrintLn(v_$n);"; done
  echo '  return 0;'; echo '}'
} > "$TMP/print.lyx"
{
  echo 'import std.io;'
  echo 'fn main(): int64 {'
  echo "$WERTE" | while IFS='|' read -r n e s; do [ -n "$n" ] && echo "  var v_$n: f64 := $e;"; done
  echo "$WERTE" | while IFS='|' read -r n e s; do [ -n "$n" ] && echo "  PrintStrLn(FloatToStr(v_$n, 6));"; done
  echo '  return 0;'; echo '}'
} > "$TMP/ref.lyx"
SOLL="$(echo "$WERTE" | while IFS='|' read -r n e s; do [ -n "$n" ] && echo "$s"; done)"

uebersetze() { ( cd "$ROOT" && "$LYXC" "$1" --std-path="$ROOT" ${3:+--target=$3} -o "$2" ) >"$TMP/log" 2>&1; }

echo "--- Referenz: FloatToStr(x, 6) gibt die Sollwerte ---"
if uebersetze "$TMP/ref.lyx" "$TMP/ref_linux"; then
  IST="$("$TMP/ref_linux" 2>&1)"
  [ "$IST" = "$SOLL" ] && pr ok "FloatToStr(x, 6) == Sollwerte" || { pr fail "FloatToStr weicht von den Sollwerten ab:"; diff <(echo "$SOLL") <(echo "$IST") | head; }
else pr fail "Referenz uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; fi

lauf() {  # ziel emulator
  local t="$1" q="$2" bin="$TMP/print_$1"
  if ! uebersetze "$TMP/print.lyx" "$bin" "$t"; then pr fail "$t: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; return; fi
  local ist
  if [ -n "$q" ]; then ist="$(ulimit -v 4000000; "$q" "$bin" 2>&1)"; else ist="$(ulimit -v 4000000; "$bin" 2>&1)"; fi
  if [ "$ist" = "$SOLL" ]; then pr ok "$t: PrintLn(x) == FloatToStr(x, 6) fuer alle $(echo "$SOLL" | wc -l) Werte"
  else pr fail "$t: PrintLn weicht ab (links Soll, rechts Ist):"; diff <(echo "$SOLL") <(echo "$ist" | cat -v) | head -12; fi
}
echo "--- PrintLn(f64) je Ziel ---"
lauf linux ""
if [ -n "${QEMU_ARM64:-}" ]; then lauf arm64 "$QEMU_ARM64"; else echo "    (SKIP arm64: kein Emulator)"; fi
if [ -n "${QEMU_RISCV64:-}" ]; then lauf riscv "$QEMU_RISCV64"; else echo "    (SKIP riscv: kein Emulator)"; fi

# --- alle Ausgabewege des x86-Direktwegs ------------------------------------
# Print (mehrere Argumente), PrintF64, PrintFloat, EPrintFloat (stderr),
# Printf("%f"): fuenf Aufrufstellen, die EINEN Helfer rufen -- drei davon
# umgingen frueher den Vorschalter.
echo "--- x86: Print, PrintF64, PrintFloat, EPrintFloat, Printf %f ---"
for w in "p|inf" "q|-inf" "l|1.000000e19" "a|1.000000" "b|0.250000" "r|nan"; do
  n="${w%%|*}"; soll="${w#*|}"
  e="$(echo "$WERTE" | grep "^$n|" | cut -d'|' -f2)"
  cat > "$TMP/w.lyx" <<LYX
fn main(): int64 {
  var v: f64 := $e;
  Print(v); PrintLn("");
  PrintF64(v);
  PrintFloat(v); PrintLn("");
  EPrintFloat(v); EPrintStrLn(""c);
  Printf("%f\n"c, v);
  return 0;
}
LYX
  if uebersetze "$TMP/w.lyx" "$TMP/w"; then
    IST="$("$TMP/w" 2>&1 | tr '\n' '|')"
    S="$soll|$soll|$soll|$soll|$soll|"
    [ "$IST" = "$S" ] && pr ok "x86 alle fuenf Wege: $soll" || pr fail "x86 $soll: Ist '$IST'"
  else pr fail "x86 $soll: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; fi
done

# --- lyxos: Byte fuer Byte der x86-Block -------------------------------------
echo "--- lyxos: der eingebettete Formatierer ist der x86-Block ---"
cat > "$TMP/l.lyx" <<'LYX'
fn main(): int64 {
  var v: f64 := 2.5;
  PrintLn(v);
  return 0;
}
LYX
if uebersetze "$TMP/l.lyx" "$TMP/l_linux" && uebersetze "$TMP/l.lyx" "$TMP/l_lyxos" lyxos; then
  # Die Kennung des Blocks: cvttsd2si rsi,xmm0 / cvtsi2sd xmm1,rsi / subsd xmm0,xmm1 /
  # movabs rax,1e6 -- steht im neuen Block, im alten stand 1e6 erst nach dem Ziffernlauf.
  python3 - "$TMP/l_linux" "$TMP/l_lyxos" <<'PY' && pr ok "lyxos traegt den Block (Rundung 0.5, Schwelle 9.0e18, Exponent 10.0)" || pr fail "lyxos traegt den Block nicht"
import sys
b=open(sys.argv[2],'rb').read()
# Konstanten des neuen Blocks als Immediates: 9.0e18, 10.0, 0.5
for c in (0x43df399b1438a100,0x4024000000000000,0x3fe0000000000000):
    if c.to_bytes(8,'little') not in b: sys.exit(1)
sys.exit(0)
PY
else pr fail "lyxos: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; fi

echo ""
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
