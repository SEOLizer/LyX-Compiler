#!/usr/bin/env bash
# tests/struct_rueckgabe_3589_test.sh -- #3589: Rueckgabekopie und Struct-Argument
# werden freigegeben, wo sie nicht entkommen. Gegenprobe auf Werte: jede Rueckgabe
# und jede Kopie bleibt korrekt, auch nachdem spaeter Bloecke gleicher Groesse
# angelegt und freigegeben wurden (sonst Use-after-free).
# Ziele: x86-64 nativ, arm64 und riscv64 unter qemu.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/wert.lyx" <<'LYX'
type P = struct { a: int64; b: int64; c: int64; d: int64; };

fn mk(i: int64): P {
  var p: P;
  p.a := i;
  p.b := i * 2;
  p.d := i + 3;
  return p;
}

fn g(p: P): int64 {
  p.a := 0 - 1;
  return p.b + p.d;
}

fn main(): int64 {
  var i: int64 := 0;
  var fehl: int64 := 0;
  var tot: int64 := 0;
  while (i < 100000) {
    var x: P := mk(i);
    var y: P := mk(i + 1);
    if x.a != i { fehl += 1; }
    if x.b != i * 2 { fehl += 1; }
    if x.d != i + 3 { fehl += 1; }
    if y.a != i + 1 { fehl += 1; }
    if g(x) != i * 2 + i + 3 { fehl += 1; }
    if x.a != i { fehl += 1; }
    tot += y.d;
    i += 1;
  }
  PrintLn(fehl);
  PrintLn(tot);
  return 0;
}
LYX
EXPECT_WERT="0
5000350000"

for ziel in x86 arm64 riscv64; do
  case "$ziel" in x86) emu=""; tf="--target=x86_64";; arm64) emu="$QEMU_ARM64"; tf="--target=arm64";; riscv64) emu="$QEMU_RISCV64"; tf="--target=riscv64";; esac
  [ "$ziel" = x86 ] || [ -n "$emu" ] || { echo "HINWEIS: kein Emulator fuer $ziel, uebersprungen"; continue; }
  if "$LYXC" --std-path="$ROOT" $tf "$TMP/wert.lyx" -o "$TMP/wert.$ziel" >"$TMP/log.$ziel" 2>&1; then
    out="$(timeout 300 $emu "$TMP/wert.$ziel" 2>&1)"; rc=$?
    if [ "$rc" -eq 0 ] && [ "$out" = "$EXPECT_WERT" ]; then ok "$ziel: Werte stimmen (Rueckgabe, Argument, Folgebloecke)"
    else nok "$ziel: rc=$rc Ausgabe '$out' erwartet '0 / 5000350000'"; fi
  else nok "$ziel: Wert-Probe baut nicht: $(grep -m1 -i error "$TMP/log.$ziel")"; fi
done

if (cd "$ROOT" && RES_ZIELE="x86 arm64 riscv" bash tools/ressourcen.sh tests/ressourcen/struct_rueckgabe.lyx >"$TMP/res.txt" 2>&1); then
  ok "Platz: tools/ressourcen.sh waechst nicht ($(grep -c '^PASS' "$TMP/res.txt") PASS)"
else nok "Platz: $(grep -v '^PASS' "$TMP/res.txt" | head -3)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
