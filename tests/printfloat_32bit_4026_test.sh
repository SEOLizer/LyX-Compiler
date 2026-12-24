#!/usr/bin/env bash
# tests/printfloat_32bit_4026_test.sh — PrintFloat auf arm-cm4/xtensa und
# `import std.io` aus einem arm_cm-.lyu-Baum (#4026).
# Orakel ist PrintFloat auf x86-64 (Byte fuer Byte). arm-cm4 laeuft ueber
# Semihosting; xtensa hat in qemu-user keine UART, dort wird nur uebersetzt —
# die Formatierfunktion ist dieselbe Lyx-Quelle.
# Vor dem Fix rot: Konstante passt nicht in 32 Bit bzw. Builtin-ID 9.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
rot() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$TMP" && timeout 300 "$LYXC" "$@" >"$TMP/c.log" 2>&1) || { grep -m2 -i error "$TMP/c.log"; return 1; }; }
arm() { timeout 20 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$1" 2>&1 | grep -v qemu | tr -d '\r'; }

{ echo "fn z(x: f64) { PrintFloat(x); PrintStr(\"\\n\"c); }"
  echo "fn main(): int64 {"
  for v in 0.0 -0.0 2.5 -1.5 3.999999999 0.9999995 1.0000005 0.1 123456.789012 -0.0000004 \
           0.0000005 0.0000025 100.0000015 8999999000000000000.0 9000000000000000000.0 9.5e18 \
           1.7976931348623157e308 1.0e19 -123456789012345678.0 4503599627370496.5 5.0e-324 6.02214076e23; do
    echo "  z($v);"
  done
  # NaN, +inf, -inf als Bitmuster: gerechnet wird auf diesen Zielen nicht.
  echo "  var t: int64 := 9221120237041090560; z(peekf64((@t) as int64));"
  echo "  t := 9218868437227405312; z(peekf64((@t) as int64));"
  echo "  t := 0 - 4503599627370496; z(peekf64((@t) as int64));"
  echo "  EPrintFloat(1.25); exit(0); return 0;"
  echo "}"; } > "$TMP/pf.lyx"

if bau --std-path="$ROOT" pf.lyx -o pf.x && "$TMP/pf.x" >"$TMP/soll" 2>&1; then ok "x86-64 Referenz"; else rot "x86-64 Referenz"; fi
if bau --std-path="$ROOT" pf.lyx --target=arm-cm4 -o pf.arm; then
  if command -v qemu-system-arm >/dev/null; then
    arm "$TMP/pf.arm" > "$TMP/ist"
    if [ "$(cat "$TMP/ist")" = "$(cat "$TMP/soll")" ]; then ok "arm-cm4 PrintFloat wie x86-64"; else rot "arm-cm4 PrintFloat: $(diff "$TMP/soll" "$TMP/ist" | head -5)"; fi
  else echo "HINWEIS: qemu-system-arm fehlt"; fi
else rot "arm-cm4 uebersetzt"; fi
sed 's/ exit(0);//' "$TMP/pf.lyx" > "$TMP/pfx.lyx"    # xtensa hat kein exit()
xt() {  # abbild: UART-Ausgabe unter qemu-xtensa
  python3 "$ROOT/tests/lib/xtensa_huelle.py" "$1" "$1.run" >/dev/null && timeout 120 python3 "$ROOT/tests/lib/xtensa_uart.py" "$QEMU_XTENSA" "$1.run"
}
if bau --std-path="$ROOT" pfx.lyx --target=esp32 -o pf.xt; then
  if [ -n "$QEMU_XTENSA" ]; then
    # EPrintFloat schreibt auf xtensa in dieselbe UART.
    got="$(xt "$TMP/pf.xt")"
    if [ "$got" = "$(cat "$TMP/soll")" ]; then ok "xtensa PrintFloat wie x86-64"; else rot "xtensa PrintFloat: $(diff "$TMP/soll" <(printf '%s' "$got") | head -5)"; fi
  else echo "HINWEIS: qemu-xtensa fehlt, xtensa nur uebersetzt"; fi
else rot "esp32 uebersetzt"; fi

# #4026: PrintInt und IntToStr ueber den ganzen int64-Bereich (xtensa).
cat > "$TMP/pi.lyx" <<'LYX'
fn z(v: int64) { PrintInt(v); PrintStr(" "c); PrintStr(IntToStr(v)); PrintStr("\n"c); }
fn main(): int64 {
  z(0); z(1); z(0 - 1); z(4294967296); z(0 - 4294967296); z(1234567890123456789);
  z(9223372036854775807); z(0 - 9223372036854775807 - 1);
  return 0;
}
LYX
python3 - > "$TMP/pi.soll" <<'PY'
for v in (0, 1, -1, 2**32, -2**32, 1234567890123456789, 2**63-1, -2**63): print(v, v)
PY
if [ -n "$QEMU_XTENSA" ]; then
  if bau --std-path="$ROOT" pi.lyx --target=esp32 -o pi.xt && [ "$(xt "$TMP/pi.xt")" = "$(cat "$TMP/pi.soll")" ]; then ok "xtensa PrintInt/IntToStr int64"; else rot "xtensa PrintInt/IntToStr int64: $(xt "$TMP/pi.xt" | head -8)"; fi
fi

# import std.io aus .lyu (arm_cm): der Baum enthaelt nur die Units, keine Quelle.
mkdir -p "$TMP/u/std" "$TMP/leer"
gebaut=1
for u in string alloc io; do
  bau --std-path="$ROOT" --compile-unit "$ROOT/std/$u.lyx" --target=arm-cm4 -o "$TMP/u/std/$u.lyu" || gebaut=0
done
printf 'import std.io;\nfn main(): int64 { PrintLn("io"c); PrintFloat(2.5); exit(0); return 0; }\n' > "$TMP/io.lyx"
if [ $gebaut = 1 ] && bau -I "$TMP/u" --std-path="$TMP/leer" io.lyx --target=arm-cm4 -o io.arm; then
  if command -v qemu-system-arm >/dev/null; then
    got="$(arm "$TMP/io.arm")"
    if [ "$got" = "$(printf 'io\n2.500000')" ]; then ok "arm_cm .lyu std.io"; else rot "arm_cm .lyu std.io: '$got'"; fi
  else ok "arm_cm .lyu std.io uebersetzt"; fi
else rot "arm_cm .lyu std.io"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
