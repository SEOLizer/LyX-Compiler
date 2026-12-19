#!/usr/bin/env bash
# tests/new_klassen_slots_3476_test.sh -- `new K[n]` mit Klassenelementen (#3476):
# der Lesepfad laedt je Slot einen ZEIGER, `new K[n]` legte aber nur genullte
# Slots an (x86 und IR: SIGSEGV). #3528: auch methodenlose Klassen werden belegt.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
# $1 = Name, $2 = Typdeklaration
arten() {
    cat > "$T/$1.lyx" <<EOL
$2
var g: array<K> := new K[2];
var h: array<K>;
fn f(p: array<K>) { p[0].a := 1; p[1].a := 3; PrintLn(p[0].a); PrintLn(p[1].m()); }
fn main(): int64 {
    var x: array<K> := new K[2]; f(x); f(g); h := new K[2]; f(h);
    return 0;
}
EOL
}
arten methode 'type K = class { a: int64; fn m(): int64 { return self.a; } };'
arten virtuell 'type K = class { a: int64; virtual fn m(): int64 { return self.a; } };'
arten abgeleitet 'type B = class { z: int64; virtual fn m(): int64 { return 0; } }; type K = class extends B { a: int64; override fn m(): int64 { return self.a; } };'
arten geerbt 'type B = class { z: int64; fn g(): int64 { return 0; } }; type K = class extends B { a: int64; fn m(): int64 { return self.a; } };'
arten struktur 'type K = struct { a: int64; fn m(): int64 { return self.a; } };'
# grosses n neben einer fremden Belegung; ein Element ueberlebt seine Funktion
cat > "$T/gross.lyx" <<'EOL'
type K = class { a: int64; fn m(): int64 { return self.a; } };
fn hol(): K { var x: array<K> := new K[3]; x[2].a := 8; var p: K := x[2]; return p; }
fn main(): int64 {
    var p: K := hol();
    var i: int64 := 0;
    while (i < 20000) { var q: K := hol(); i := i + 1; }
    PrintLn(p.a);
    var e: array<K> := new K[](4); PrintLn(len(e)); push(e, p); PrintLn(e[0].a);
    var n: int64 := 100000;
    var w: array<int64> := new int64[4]; w[0] := 7;
    var x: array<K> := new K[n];
    i := 0; while (i < n) { x[i].a := i; i := i + 1; }
    var f: int64 := 0;
    i := 0; while (i < n) { if (x[i].a != i) { f := f + 1; } i := i + 1; }
    PrintLn(f); PrintLn(w[0]);
    return 0;
}
EOL
cat > "$T/leer.lyx" <<'EOL'
type K = class { a: int64; };
fn main(): int64 { var x: array<K> := new K[2]; if (x[1] == null) { PrintLn(1); } else { PrintLn(0); } return 0; }
EOL
# Methode NUR in der Basis: x86 (cg_istStructTyp) und IR (_tregHatMethodeG)
# entscheiden getrennt, ob belegt wird -- hier koennten sie auseinanderlaufen.
arten nurbasis 'type B = class { z: int64; fn g(): int64 { return 0; } }; type K = class extends B { a: int64; fn m(): int64 { return self.a; } };'
sed -i 's/fn m(): int64 { return self.a; } };$/};/; s/p\[1\]\.m()/p[1].a/' "$T/nurbasis.lyx"
# `a[i] := o` in Local, Parameter, Global und Feld (Klasse > 8 Byte)
cat > "$T/zuw.lyx" <<'EOL'
type K = class { a: int64; b: int64; virtual fn m(): int64 { return self.a; } };
var g: array<K>;
fn f(p: array<K>, o: K) { p[0] := o; PrintLn(p[0].a); PrintLn(p[1].a); PrintLn(p[0].m()); }
fn main(): int64 {
    var o: K := new K(); o.a := 5;
    var x: array<K> := new K[2]; f(x, o);
    var y: array<K> := new K[2]; y[0] := o; PrintLn(y[0].a); PrintLn(y[1].a); PrintLn(y[0].m());
    g := new K[2]; g[0] := o; PrintLn(g[0].a); PrintLn(g[1].a); PrintLn(g[0].m());
    return 0;
}
EOL
cat > "$T/feld.lyx" <<'EOL'
type K = class { a: int64; b: int64; virtual fn m(): int64 { return self.a; } };
type H = class { x: array<K>; };
fn main(): int64 { var h: H := new H(); h.x := new K[2]; var o: K := new K(); o.a := 5; h.x[0] := o; PrintLn(h.x[0].a); PrintLn(h.x[1].a); PrintLn(h.x[0].m()); return 0; }
EOL
# abgeleiteter Typ (`var x := new K[2]`): arm64/riscv64 weisen ihn mit #2134 ab, auch ohne diesen Fix
cat > "$T/inferiert.lyx" <<'EOL'
type K = class { a: int64; fn m(): int64 { return self.a; } };
fn main(): int64 { var x := new K[2]; x[0].a := 1; x[1].a := 3; PrintLn(x[0].a); PrintLn(x[1].a); return 0; }
EOL
soll=$'1\n3\n1\n3\n1\n3'
for z in x86_64: arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    [ -z "$q" ] && [ "$(uname -m)" != x86_64 ] && continue
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }; }
    opt=; [ -n "$q" ] && opt=--target=$ziel
    extra=; [ -z "$q" ] && extra="feld inferiert"
    for n in methode virtuell abgeleitet geerbt nurbasis struktur zuw gross leer $extra; do
        case $n in gross) s=$'8\n0\n8\n0\n7';; leer) s=0;; zuw) s=$'5\n0\n5\n5\n0\n5\n5\n0\n5';;
                   feld) s=$'5\n0\n5';; inferiert) s=$'1\n3';; *) s=$soll;; esac
        "$LYXC" --std-path=. $opt "$T/$n.lyx" -o "$T/$n.$ziel" > "$T/log" 2>&1 || { nok "$ziel $n Bau" "$(grep -i error "$T/log")"; continue; }
        aus="$(timeout 30 $q "$T/$n.$ziel" 2>&1)"; rc=$?
        [ "$aus" = "$s" ] && [ $rc -eq 0 ] && ok "$ziel $n" || nok "$ziel $n" "rc=$rc '$(echo $aus)'"
    done
done
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
