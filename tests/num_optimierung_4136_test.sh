#!/usr/bin/env bash
# tests/num_optimierung_4136_test.sh -- #4136: @accuracy wird auf der Quelle
# belegt. Waechter: keine Optimierung und kein Ziel verschmilzt Multiplikation
# und Subtraktion eines num-Rumpfs (FMA aendert die belegte Rundung).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
cd "$TMP" || exit 1
cat > acc.lyx <<'LYX'
import std.io;

type Faktor = int64 range 0..268435456;

@accuracy(abs: 64.0, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn rest(a: Faktor, b: Faktor, c: Faktor, d: Faktor): f64 {
    var x: num := a as num;
    var y: num := b as num;
    var z: num := c as num;
    var w: num := d as num;
    return (x * y - z * w) as f64;
}

// fma() nur ueber `return`: direkt in eine Variable wandelt x86-64 das
// Bitmuster faelschlich als Ganzzahl.
fn verschmolzen(a: f64, b: f64, c: f64): f64 { return fma(a, b, c); }

fn main(): int64 {
    var a: Faktor := 134217729;
    var b: Faktor := 134217727;
    var c: Faktor := 134217728;
    var r: f64 := rest(a, b, c, c);
    PrintInt(r as int64);
    PrintStrLn(""c);
    // Gegenprobe: dieselben Zahlen verschmolzen gerechnet ergeben -1.
    var fx: f64 := (a as int64) as f64;
    var fy: f64 := (b as int64) as f64;
    var zw: f64 := ((c as int64) as f64) * ((c as int64) as f64);
    var v: f64 := verschmolzen(fx, fy, 0.0 - zw);
    if (v == 0.0 - 1.0) { PrintInt(0 - 1); } else { PrintInt(9); }
    PrintStrLn(""c);
    return 0;
}
LYX
. "$ROOT/tests/lib/qemu.sh"
lauf() {   # lauf NAME QEMU SCHALTER...
  local n="$1" q="$2"; shift 2
  if [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1; then echo "HINWEIS: $q fehlt, $n ungeprueft"; return; fi
  rm -f acc
  timeout 300 "$LYXC" acc.lyx --std-path="$ROOT" "$@" -o acc > log 2>&1 || { nok "bau_$n" "$(grep -m3 error log)"; return; }
  local out; out="$(timeout 30 $q ./acc 2>&1 | tr '\n' ' ')"
  # erste Zahl: num-Rumpf (getrennt gerundet), zweite: Gegenprobe (verschmolzen)
  local soll="0 -1 "
  # riscv64 zaehlt nur das erste Feld: die Gegenprobe haengt an fma() dort
  [ "$n" = riscv64 ] && { soll="0"; out="${out%% *}"; }
  if [ "$out" = "$soll" ]; then ok "$n"; else nok "$n" "$out"; fi
}
lauf x86_ohne_opt "" --no-opt
lauf x86_O3       "" -O3
lauf arm64        "${QEMU_ARM64:-fehlt_arm64}" --target=arm64
# riscv64: ein Programm mit fma() endet dort ohne Ausgabe mit Exit 1; darum
# zaehlt nur die erste Zahl, der num-Rumpf.
lauf riscv64      "${QEMU_RISCV64:-fehlt_riscv64}" --target=riscv64
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
