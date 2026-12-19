#!/usr/bin/env bash
# tests/verbund_einmal_3515_test.sh -- #3515: `+=`, `++` usw. werten das Ziel
# EINMAL aus. Gezaehlt werden die Aufrufe je Form und geprueft, welches Element
# beschrieben wurde (vorher: 2 Aufrufe, aus a[1] gelesen, in a[2] geschrieben).
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
ROOT=$PWD
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/p.lyx" <<'EOL'
unit main;
import std.alloc;
type K = class { f: int64; a: array<int64>; fn plus() { self.a[nx()] += 7; } };
var n: int64 := 0;
var obj: K;
fn nx(): int64 { n := n + 1; return n; }
fn ko(): K { n := n + 1; return obj; }
fn zeig(x: int64) { PrintInt(n); PrintStr(":"); PrintInt(x); PrintStr(" "); n := 0; }
var g: array<int64>;
fn spaeter() { defer g[nx()] += 1; }
fn main(): int64 {
    var a: int64[8];
    var i: int64 := 0;
    while (i < 8) { a[i] := 10 * i; i := i + 1; }
    a[nx()] += 1;  zeig(a[1] * 1000 + a[2]);
    a[nx()]++;     zeig(a[1] * 1000 + a[2]);
    a[nx()]--;     zeig(a[1] * 1000 + a[2]);
    a[nx() + 2] -= 5;  zeig(a[3]);
    a[nx()] *= 3;  zeig(a[1]);
    a[nx()] /= 3;  zeig(a[1]);
    a[nx()] %= 4;  zeig(a[1]);
    obj := new K();
    obj.a := new int64[8];
    ko().f += 5;   zeig(obj.f);
    ko().f++;      zeig(obj.f);
    ko().a[nx()] += 2;  zeig(obj.a[2]);
    obj.a[nx()]++;      zeig(obj.a[1]);
    obj.plus();         zeig(obj.a[1]);
    var x: int64 := 1; x += nx(); zeig(x);
    var j: int64 := 0;
    // in einer Schleife: je Durchlauf genau einmal
    while (j < 3) { a[nx() + 3] += 1; j := j + 1; } zeig(a[4] + a[5] + a[6]);
    var p: array<int64> := new int64[4];
    p[nx()] += 9;  zeig(p[1]);
    // rechte Seite NACH dem Ziel: a[1] waechst um nx()=2, nicht um 1.
    a[1] := 0; a[nx()] += nx(); zeig(a[1]);
    // Schritt im for-Kopf und defer laufen denselben Weg.
    for k := 0; k < 3; a[nx() + 3]++ { k := k + 1; } zeig(a[4] + a[5] + a[6]);
    g := new int64[4]; spaeter(); zeig(g[1]);
    PrintStr("\n");
    return 0;
}
EOL
soll="1:11020 1:12020 1:11020 1:25 1:33 1:11 1:3 1:5 1:6 2:2 1:1 1:8 1:2 3:153 1:9 2:2 3:156 1:1 "
for o in -O0 -O2; do
for z in "x86_64:" "arm64:${QEMU_ARM64:-fehlt}" "riscv:${QEMU_RISCV64:-fehlt}"; do
    ziel=${z%%:*}; q=${z#*:}
    if ! "$LYXC" "$T/p.lyx" --std-path="$ROOT" --target=$ziel $o -o "$T/$ziel" >"$T/$ziel.log" 2>&1; then nok "$ziel" "uebersetzt nicht: $(grep -i error "$T/$ziel.log" | head -1)"; continue; fi
    if [ -n "$q" ] && ! command -v "$q" >/dev/null; then ok "$ziel (nur uebersetzt)"; continue; fi
    ist=$($q "$T/$ziel")
    if [ "$ist" = "$soll" ]; then ok "$ziel $o"; else nok "$ziel $o" "$ist"; fi
done
done
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
