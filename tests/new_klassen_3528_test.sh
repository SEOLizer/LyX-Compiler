#!/usr/bin/env bash
# tests/new_klassen_3528_test.sh -- #3528: `new K[n]` hat jeden Klassen-Slot
# belegt (auch methodenlos), `struct` (auch mit fn) liegt inline
# und wird bei a[i] := s, push und im Literal kopiert. x86-64, arm64, riscv64.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null

# $1 Name, $2 erwartete Ausgabe (einzeilig); Quelle steht in $T/$1.lyx
lauf() {
    local z q opt aus rc
    for z in x86_64: arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
        q=${z#*:}; z=${z%:*}; opt=
        [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $z: $q fehlt"; continue; }; opt=--target=$z; }
        rm -f "$T/p"
        "$LYXC" --std-path=. $opt "$T/$1.lyx" -o "$T/p" >"$T/log" 2>&1 || { echo "FAIL $z $1 Bau: $(grep -m1 -i error "$T/log")"; FAIL=$((FAIL+1)); continue; }
        aus="$(timeout 30 $q "$T/p" 2>&1)"; rc=$?; aus=$(echo $aus)
        if [ "$aus" = "$2" ] && [ $rc -eq 0 ]; then PASS=$((PASS+1)); else echo "FAIL $z $1: rc=$rc '$aus', erwartet '$2'"; FAIL=$((FAIL+1)); fi
    done
}

cat > "$T/methodenlos.lyx" <<'EOL'
import std.io;
type K = class { a: int64; };
type W = class { a: int64; b: int64; };
fn main(): int64 {
  var w: W[] := new W[2]; w[0].a := 1; w[1].b := 2; PrintLn(w[0].a + w[1].b);
  var x: K[] := new K[2]; x[0].a := 1; x[1].a := 5; PrintLn(x[0].a + x[1].a);
  return 0;
}
EOL
lauf methodenlos "3 6"

cat > "$T/struct_fn.lyx" <<'EOL'
import std.io;
type S = struct { a: int64; b: int64; fn m(): int64 { return self.a; } };
fn main(): int64 { var o: S; o.a := 5; var x: S[] := new S[2]; x[0] := o; o.a := 9; PrintLn(x[0].a); var y: S[] := [o]; o.a := 11; PrintLn(y[0].a); push(y,o); o.a := 12; PrintLn(y[1].a); return 0; }
EOL
lauf struct_fn "5 9 11"

cat > "$T/abgeleitet.lyx" <<'EOL'
import std.io;
type B = class { z: int64; };
type D = class extends B { a: int64; };
type E = class { z: int64; fn q(): int64 { return 0; } };
type F = class extends E { a: int64; };
fn main(): int64 { var x: D[] := new D[2]; var y: F[] := new F[2]; y[1].a := 3; PrintLn(y[1].a); x[1].a := 4; PrintLn(x[1].a); return 0; }
EOL
lauf abgeleitet "3 4"

cat > "$T/struct_voll.lyx" <<'EOL'
import std.io;
type T = struct { a: int64; fn m(): int64 { return self.a; } };
type U = struct { a: int64; b: int64; fn m(): int64 { return self.b; } fn v(): int64 { return self.a; } };
type H = class { x: U[]; y: [2]U; };
var gf: T[2];
fn main(): int64 {
  var a: T[] := new T[2]; a[0].a := 3; var o: T; o.a := 8; a[1] := o; o.a := 9; var v1: int64 := a[0].m(); PrintLn(v1); var v2: int64 := a[1].m(); PrintLn(v2); push(a, o); o.a := 1; var v3: int64 := a[2].m(); PrintLn(v3);
  var u: U[] := new U[2]; u[0].a := 4; u[0].b := 6; var v4: int64 := u[0].v() + u[1].v(); PrintLn(v4); var v5: int64 := u[0].m(); PrintLn(v5);
  var w: U; w.a := 2; w.b := 1; u[1] := w; w.a := 7; var v6: int64 := u[1].v(); PrintLn(v6); push(u, w); w.a := 8; var v7: int64 := u[2].v(); PrintLn(v7); var z: U := u[2]; var v8: int64 := z.v(); PrintLn(v8);
  var h: H := new H(); h.x := new U[2]; h.x[1] := w; w.a := 100; var v9: int64 := h.x[1].v(); PrintLn(v9); var v10: int64 := h.x[1].a; PrintLn(v10);
  var f: T[2]; f[0] := o; o.a := 50; var v11: int64 := f[0].m(); PrintLn(v11); gf[1] := o; o.a := 60; var v12: int64 := gf[1].m(); PrintLn(v12); var v13: int64 := f[1].m(); PrintLn(v13);
  return 0;
}
EOL
lauf struct_voll "3 8 9 4 6 2 7 7 8 8 1 50 0"

cat > "$T/literal.lyx" <<'EOL'
import std.io;
type S = struct { a: int64; b: int64; };
fn main(): int64 { var o: S; o.a := 5; var y: S[] := [o]; o.a := 11; PrintLn(y[0].a); var z: S[] := []; z := [o, o]; o.a := 1; PrintLn(z[1].a); return 0; }
EOL
lauf literal "5 11"

cat > "$T/ohne_typ.lyx" <<'EOL'
import std.io;
type K = class { a: int64; fn m(): int64 { return self.a; } };
type H = struct { x: K[]; };
type G = class { x: K[]; };
fn main(): int64 { var x := new K[2]; x[0].a := 1; PrintLn(x[0].m()); var h: G := new G(); h.x := new K[2]; h.x[0].a := 5; PrintLn(h.x[0].a); return 0; }
EOL
lauf ohne_typ "1 5"

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
