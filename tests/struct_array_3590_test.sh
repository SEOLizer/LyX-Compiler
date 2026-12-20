#!/usr/bin/env bash
# tests/struct_array_3590_test.sh -- #3590: ein Struct mit festem Array-Feld
# (`v: [4]int64`) wird lokal, kopiert und zurueckgegeben, ohne dass sein Platz
# je Durchlauf waechst (Messung in tools/ressourcen.sh) UND ohne dass Werte nach
# Folgeallokationen kippen (use-after-free, Alias-Check).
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

# Werte: jede Kopie und jede Rueckgabe bleibt unberuehrt, auch nach Folgeallokationen.
cat > "$TMP/wert.lyx" <<'LYX'
type S = struct { v: [4]int64; n: int64; };

fn mk(i: int64): S {
  var s: S;
  s.v[0] := i;
  s.v[3] := i + 3;
  s.n := i * 10;
  return s;
}

fn summe(s: S): int64 {
  var t: S := s;
  t.v[0] := 999;
  return s.v[0] + s.v[3] + s.n;
}

fn main(): int64 {
  var i: int64 := 0;
  var fehl: int64 := 0;
  var tot: int64 := 0;
  while (i < 100000) {
    var a: S := mk(i);
    if a.v[0] != i { fehl += 1; }
    if a.v[3] != i + 3 { fehl += 1; }
    if a.n != i * 10 { fehl += 1; }
    var b: S := a;
    b.v[1] := 7;
    if a.v[1] != 0 { fehl += 1; }
    if summe(a) != 12 * i + 3 { fehl += 1; }
    if a.v[0] != i { fehl += 1; }
    tot += a.v[3];
    i += 1;
  }
  PrintLn(fehl);
  PrintLn(tot);
  return 0;
}
LYX
EXPECT_WERT="0
5000250000"

probe() { # ziel -> $GEB
  local tf="--target=$1"; [ "$1" = x86 ] && tf="--target=x86_64"
  "$LYXC" --std-path="$ROOT" $tf "$TMP/wert.lyx" -o "$TMP/wert.$1" >"$TMP/log.$1" 2>&1 ||
    { echo "  Bau $1: $(grep -m1 -i error "$TMP/log.$1")"; return 1; }
  GEB="$TMP/wert.$1"
}

for ziel in x86 arm64 riscv64; do
  case "$ziel" in x86) emu="";; arm64) emu="$QEMU_ARM64";; riscv64) emu="$QEMU_RISCV64";; esac
  [ "$ziel" = x86 ] || [ -n "$emu" ] || { echo "HINWEIS: kein Emulator fuer $ziel, uebersprungen"; continue; }
  if probe "$ziel"; then
    out="$(timeout 300 $emu "$GEB" 2>&1)"; rc=$?
    if [ "$rc" -eq 0 ] && [ "$out" = "$EXPECT_WERT" ]; then ok "$ziel: Werte stimmen (Kopie, Rueckgabe, Alias)"
    else nok "$ziel: rc=$rc Ausgabe '$out' erwartet '0 / 5000250000'"; fi
  else nok "$ziel: Wert-Probe baut nicht"; fi
done

# Platz: Messung ueber das Werkzeug, Schwelle 1 MiB Wachstum zwischen n und 10n.
if (cd "$ROOT" && RES_ZIELE="x86 arm64 riscv" bash tools/ressourcen.sh tests/ressourcen/strukt_array.lyx >"$TMP/res.txt" 2>&1); then
  ok "Platz: tools/ressourcen.sh waechst nicht ($(grep -c '^PASS' "$TMP/res.txt") PASS)"
else nok "Platz: $(grep -v '^PASS' "$TMP/res.txt" | head -3)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
