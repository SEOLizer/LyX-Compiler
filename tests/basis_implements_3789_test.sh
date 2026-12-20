#!/usr/bin/env bash
# tests/basis_implements_3789_test.sh — #3789: Basisklasse ohne VMT, deren
# Ableitung `implements` zusagt: Aufruf ueber das Interface (rc 139 auf x86),
# `basis as I` (invalid cast) und Basisfelder ueber den Basistyp (arm64/riscv
# lasen die Kennung). Dazu `new alias.T` (brach mit "undefined function").
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/basis.lyx" <<'LYX'
type Z = interface { fn Zahl(): int64; };
type A = class { x: int64; };
type B = class extends A implements Z { y: int64; fn Zahl(): int64 { return self.y; } };
type C = class extends B { fn Q(): int64 { return 1; } };
fn lies(a: A): int64 { return a.x; }
fn main(): int64 {
    var b: B := new B(); b.x := 3; b.y := 7;
    var z: Z := b as Z; PrintLn(z.Zahl());
    var a: A := b;
    PrintLn(a.x); PrintLn(lies(b));
    a.x := 4; PrintLn(b.x);
    var z2: Z := a as Z; PrintLn(z2.Zahl());
    var c: C := new C(); c.y := 8;
    var z3: Z := c as Z; PrintLn(z3.Zahl());
    var nur: A := new A();
    var z4: Z? := nur as? Z; PrintLn(z4 == null as int64);
    return 0;
}
LYX
printf '7\n3\n3\n4\n7\n8\ntrue\n' > "$TMP/basis.soll"

mkdir -p "$TMP/u"
printf 'unit u.k;\npub type S = class { a: int64; };\npub type T = class { c: int64; };\n' > "$TMP/u/k.lyx"
cat > "$TMP/neu.lyx" <<'LYX'
import u.k as k;
fn main(): int64 {
    var s := new k.S(); s.a := 5;
    var x: int64 := s.a; PrintLn(x);
    var t := s as k.T;
    return 0;
}
LYX
printf 'import u.k as k;\nfn main(): int64 { var s := new k.Nix(); return 0; }\n' > "$TMP/nix.lyx"

lauf() {   # <ziel> <emulator>
    local t="$1" q="$2" out rc
    [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $t ($q fehlt)"; return; }
    if "$LYXC" "$TMP/basis.lyx" --target="$t" --std-path="$ROOT" -o "$TMP/bin" >"$TMP/log" 2>&1; then
        out="$($q "$TMP/bin")"; rc=$?
        [ "$rc" = 0 ] && [ "$out" = "$(cat "$TMP/basis.soll")" ] && ok "$t Basis+implements" || no "$t Basis+implements rc=$rc: $out"
    else no "$t Basis+implements baut nicht"; fi
    if "$LYXC" "$TMP/neu.lyx" --target="$t" --std-path="$ROOT" -I "$TMP" -o "$TMP/bin2" >"$TMP/log" 2>&1; then
        out="$($q "$TMP/bin2" 2>&1)"; rc=$?
        [ "$rc" = 1 ] && [ "$out" = "$(printf '5\ninvalid cast')" ] && ok "$t new k.S / as k.T" || no "$t new k.S rc=$rc: $out"
    else no "$t new k.S baut nicht: $(grep -m1 -E 'error|lyxc:' "$TMP/log")"; fi
}
lauf x86_64 ""
lauf arm64 "${QEMU_ARM64:-qemu-aarch64}"
lauf riscv64 "${QEMU_RISCV64:-qemu-riscv64}"

if "$LYXC" "$TMP/nix.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/nixbin" >"$TMP/log" 2>&1; then no "new k.Nix angenommen"
elif grep -q 'kein Typ dieses Namens' "$TMP/log"; then ok "new k.Nix gemeldet"
else no "new k.Nix: falsche Meldung"; fi

echo "basis_implements_3789: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
