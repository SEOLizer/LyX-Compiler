#!/usr/bin/env bash
# tests/dec_ir_test.sh — #3699: @decision(exact) auf dem IR-Weg (arm64, riscv64)
# unter qemu: Vollraster je Profil, Grenzfaelle und Umformungen (std.rat als
# Orakel), weite Grenzen, mit und ohne ir_optimize; nicht freigegebene Ziele DEC007.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0; GEMESSEN=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
bau() { rm -f "$2"; "$LYXC" "$1" --std-path="$ROOT" --target="$3" -o "$2" "${@:4}" > "$TMP/bau.log" 2>&1; }
meld() { grep -m3 -E 'error|DEC|NUM' "$TMP/bau.log"; }

python3 -I "$ROOT/tests/lib/dec_erzeuge.py" formen "$TMP/f.lyx"
WEIT="000000 000000 001000 001000 101000 111000 111100 011001"
for fall in "linux-arm64|$QEMU_ARM64" "linux-riscv64|$QEMU_RISCV64"; do
  z="${fall%|*}"; q="${fall#*|}"
  [ -n "$q" ] || { echo "HINWEIS $z: kein qemu, nicht gemessen"; continue; }
  GEMESSEN=$((GEMESSEN+1))
  for prof in 'mode: precision, bits: 53' 'mode: adaptive, bits: 24, max_bits: 53' 'mode: fixed, width: 32, frac: 19'; do
    python3 -I "$ROOT/tests/lib/dec_erzeuge.py" raster "$TMP/r.lyx" "$prof"
    if bau "$TMP/r.lyx" "$TMP/r" "$z" && [ "$("$q" "$TMP/r" 2>&1)" = "4004001 0" ]; then ok "$z Raster $prof"; else no "$z Raster $prof" "$(meld)"; fi
  done
  for o in -O0 -O2; do
    if bau "$TMP/f.lyx" "$TMP/f" "$z" $o && [ "$("$q" "$TMP/f" 2>&1)" = "1680840 0" ]; then ok "$z Formen $o"; else no "$z Formen $o" "$(meld) $("$q" "$TMP/f" 2>&1 | head -3)"; fi
    if bau "$ROOT/tests/lib/dec_weit.lyx" "$TMP/w" "$z" $o && [ "$("$q" "$TMP/w" 2>&1)" = "$WEIT" ]; then ok "$z weite Grenzen $o"; else no "$z weite Grenzen $o" "$(meld) $("$q" "$TMP/w" 2>&1 | head -3)"; fi
  done
  # Adaptiv mit Abbruch: auch hier DEC004 genau dann, wenn das Programm abbricht.
  for m in "" "@decision(exact)"; do
    cat > "$TMP/a.lyx" <<LYX
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.00000000000005, rel: 0.0)
@numeric(mode: adaptive, bits: 24, max_bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return ((x / 10) * 10) as f64; }
fn main(): int64 {
  var v: int64 := -1000;
  while (v <= 1000) { var raw: Raw := v; $m if (degrees(raw) >= 20.3) { } v := v + 1; }
  return 0;
}
LYX
    if [ -z "$m" ]; then
      if bau "$TMP/a.lyx" "$TMP/a" "$z" && "$q" "$TMP/a" 2>&1 | grep -q NUM_ACCURACY_UNPROVEN; then ok "$z unmarkiert bricht ab"; else no "$z Laufzeitabbruch" "$(meld)"; fi
    elif ! bau "$TMP/a.lyx" "$TMP/a" "$z" && grep -q DEC004 "$TMP/bau.log" && [ ! -e "$TMP/a" ]; then ok "$z DEC004"; else no "$z DEC004" "$(meld)"; fi
  done
done
[ $GEMESSEN -gt 0 ] || { echo "SKIP: kein qemu"; exit 77; }
echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
