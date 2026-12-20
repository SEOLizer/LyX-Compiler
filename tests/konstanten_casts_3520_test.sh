#!/usr/bin/env bash
# #3520: Konstanten und Casts. `f as int8` kuerzte auf x86-64 die IEEE-Bits,
# `con K := 300 as int8` blieb 300, und `con BIG: uint64 := max` verglich,
# teilte und schob vorzeichenbehaftet (auch importiert und in @if). Gemessen
# werden die WERTE auf drei Zielen und zwei Optimierungsstufen.
# #3565: Gleitkomma nach Ganzzahl saettigt auf den ZIELTYP (200.0 as int8 = 127,
# 70000.0 as int16 = 32767), nicht mehr umgebrochen. Die vier Gleitkomma-Erwartungen
# sind auf diese Entscheidung umgestellt; die Ganzzahl-Casts (200 as int8 = -56) bleiben.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
printf 'unit k;\npub con IBIG: uint64 := 18446744073709551615;\npub con IKN: int64 := 300 as int8;\npub con ISCHMAL: uint32 := 5;\n' > "$T/k.lyx"
cat > "$T/p.lyx" <<'LYX'
con K: int64 := 300 as int8;
con K2 := 200 as int8;
con U: int64 := (0 - 1) as uint32;
con FK: int64 := 200.0 as int8;
con BIG: uint64 := 18446744073709551615;
con BG: bool := BIG > 1;
con KL: bool := 1 > BIG;
con HALB: uint64 := BIG / 2;
con REST: uint64 := BIG % 10;
con SCH: uint64 := BIG >> 60;
var gK: int64 := 300 as int8;
con GC32: uint32 := 5;
var gB: bool := BIG > 1;
import k;
fn zahl(v: int64) { PrintLn(v); }
fn wahr(c: bool) { if (c) { PrintStr("j\n"); } else { PrintStr("n\n"); } }
fn main(): int64 {
    var f: f64 := 200.0;
    wahr((f as int8) < 0);
    zahl(f as int8); zahl(f as uint8); zahl(f as int16);
    var g: f64 := 100.0; zahl(g as int8);
    var m: f64 := 70000.0; zahl(m as int16); zahl(m as int32); zahl(m as uint64);
    zahl(K); zahl(K2); zahl(U); zahl(FK); zahl(gK);
    wahr(BG); wahr(KL); wahr(gB);
    wahr(BIG > 1); wahr(1 > BIG); wahr(1 < BIG);
    if (BIG > 1) { PrintStr("j\n"); } else { PrintStr("n\n"); }
    zahl(HALB as int64); zahl(REST as int64); zahl(SCH as int64);
    var h: uint64 := BIG / 2; zahl(h as int64);
    var r: uint64 := BIG % 10; zahl(r as int64);
    var s: uint64 := BIG >> 60; zahl(s as int64);
    con LB: uint64 := 18446744073709551615;
    wahr(LB > 1);
    if (IBIG > 1) { PrintStr("j\n"); } else { PrintStr("n\n"); }
    var ih: uint64 := IBIG / 2; zahl(ih as int64);
    var ik: int64 := IKN; zahl(ik);
    con C32: uint32 := 5;
    var neg: int64 := 0 - 1;
    wahr(C32 > neg); wahr(GC32 > neg); wahr(ISCHMAL > neg);
    @if (BIG > 1) { PrintStr("atif-j\n"); } @else { PrintStr("atif-n\n"); }
    return 0;
}
LYX
printf '%s\n' n 127 200 200 100 32767 70000 70000 44 -56 4294967295 127 44 j n j j n j j 9223372036854775807 5 15 9223372036854775807 5 15 j j 9223372036854775807 44 n n n atif-j > "$T/soll"
for z in x86_64 arm64 riscv; do
  emu=""; [ $z = arm64 ] && emu="$QEMU_ARM64"; [ $z = riscv ] && emu="$QEMU_RISCV64"
  [ $z = x86_64 ] || [ -n "$emu" ] || { echo "FAIL qemu fuer $z fehlt"; FAIL=1; continue; }
  for o in -O0 -O2; do
    rm -f "$T/bin"
    "$LYXC" --std-path="$ROOT" -I "$T" --target=$z $o "$T/p.lyx" -o "$T/bin" >"$T/log" 2>&1 || { echo "FAIL $z $o uebersetzt nicht"; FAIL=1; continue; }
    (ulimit -c 0; $emu "$T/bin" >"$T/out" 2>&1)
    if cmp -s "$T/soll" "$T/out"; then echo "PASS $z $o"
    else echo "FAIL $z $o: $(diff "$T/soll" "$T/out" | tr '\n' ' ')"; FAIL=1; fi
  done
done
exit $FAIL
