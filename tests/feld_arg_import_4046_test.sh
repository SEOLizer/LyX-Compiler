#!/usr/bin/env bash
# tests/feld_arg_import_4046_test.sh -- #4046: festes Array-Feld als Argument einer
# IMPORTIERTEN Funktion, aus der Quelle und aus der .lyu (Parameter-Flags Bit 4/5).
# Beide Seiten: was der Rumpf vertraegt, rechnet; alles andere wird abgewiesen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP"
FAIL=0
H='type H = struct { a: int64[4]; };'

cat > fa.lyx <<'E'
unit fa;
pub var g: int64 := 0;
fn hilf(x: int64[4]): int64 { return x[1]; }
pub fn lies(x: int64[4]): int64 { return x[0] + hilf(x) + len(x); }
pub fn schreib(x: int64[4], v: int64): int64 { x[1] := v; return x[1]; }
pub fn behalt(x: int64[4]): int64 { var y: int64[4] := x; return y[0]; }
pub fn zeiger(x: int64[4], p: ^int64): int64 { x[0] := 1; p^ := 2; return 0; }
pub fn wirft(x: int64[4]) { x[0] := 1; throw 3; }
pub fn feld(x: int64[4]) { x[0] := 1; g := 1; }
pub fn gen<T>(x: int64[4], t: T): int64 { return x[0]; }
E
printf 'import fa;\n%s\nvar m: H;\nfn main(): int64 { var h: H; h.a[0] := 3; h.a[1] := 4; PrintInt(lies(h.a)); PrintInt(schreib(h.a, 9)); PrintInt(h.a[1]); PrintInt(lies(h.a)); feld(h.a); PrintInt(h.a[0]); return 0; }\n' "$H" > ok.lyx
i=0
for z in behalt:'behalt(h.a)' zeiger:'zeiger(h.a, null)' wirft:'wirft(h.a)' modul:'lies(m.a)' doppelt:'schreib(h.a, h.a[0])' generisch:'gen<int64>(h.a, 1)'; do
  printf 'import fa;\n%s\nvar m: H;\nfn main(): int64 { var h: H; %s; return 0; }\n' "$H" "${z#*:}" > "n_${z%%:*}.lyx"
done

lauf() {   # $1 = Herkunft, $2.. = Zusatzargumente
  local her="$1"; shift
  local z t run got n
  local ziele="linux arm64 riscv64"; [ "$her" = lyu ] && ziele="arm64 riscv64"   # x86 ruft keine .lyu
  for z in $ziele; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    [ "$her" = lyu ] && { mv fa.lyx fa.quelle; rm -f fa.lyu; cp fa.quelle q.lyx; mv q.lyx fa.lyx
        "$LYXC" fa.lyx --compile-unit $t -o fa.lyu >c.log 2>&1 || { echo "FAIL .lyu ($z): $(grep -m2 -i error c.log)"; FAIL=1; }
        rm -f fa.lyx; }
    rm -f p.bin
    "$LYXC" ok.lyx -I . --std-path="$ROOT" $t -o p.bin >c.log 2>&1
    if [ -f p.bin ]; then
      run=""; [ "$z" = arm64 ] && run="$QEMU_ARM64"; [ "$z" = riscv64 ] && run="$QEMU_RISCV64"
      got="$(timeout 60 $run ./p.bin 2>&1)"
      if [ "$got" = 1199161 ]; then echo "PASS $her ($z)"; else echo "FAIL $her ($z): '$got' statt '1199161'"; FAIL=1; fi
    else echo "FAIL $her ($z) uebersetzt nicht: $(grep -m2 -i error c.log)"; FAIL=1; fi
    if [ "$z" = linux ] || [ "$her$z" = lyuarm64 ]; then
      for n in n_*.lyx; do
        if "$LYXC" "$n" -I . --std-path="$ROOT" $t -o n.bin >c.log 2>&1; then echo "FAIL $her ${n%.lyx} angenommen"; FAIL=1
        elif grep -q 'Feld als Argument' c.log; then echo "PASS $her ${n%.lyx} abgewiesen"
        else echo "FAIL $her ${n%.lyx}: $(grep -m1 -i error c.log)"; FAIL=1; fi
      done
    fi
    [ "$her" = lyu ] && { rm -f fa.lyu; mv fa.quelle fa.lyx; }
  done
}
lauf quelle
lauf lyu
exit $FAIL
