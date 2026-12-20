#!/usr/bin/env bash
# tests/fnfeld_struct_spaeter_3790_test.sh — #3790: fn-Feld mit Struct-Rueckgabe,
# Struct erst NACH der Klasse deklariert (auch aus einer importierten Unit). Die
# Groesse stand beim Layout-Bau noch nicht fest (0): x86 rief ohne Rueckgabeplatz.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

TYPEN='type C = class { f: fn(int64): P; n: int64; };
type P = struct { a: int64; b: int64; c: int64; };'
RUMPF='fn mk(x: int64): P { var p: P; p.a := x; p.b := x+1; p.c := x+2; return p; }
fn main(): int64 {
    var o: C := new C(); o.f := mk; o.n := 5;
    var r: P := o.f(4);
    var a: int64 := r.a; var b: int64 := r.b; var c: int64 := r.c; var n: int64 := o.n;
    PrintLn(a); PrintLn(b); PrintLn(c); PrintLn(n);
    return 0;
}'
printf '%s\n%s\n' "$TYPEN" "$RUMPF" > "$TMP/lokal.lyx"
printf 'unit ik;\n%s\n' "${TYPEN//type /pub type }" > "$TMP/ik.lyx"
printf 'import ik;\n%s\n' "$RUMPF" > "$TMP/fremd.lyx"

pruefe() {   # <name> <quelle> <ziel> <emulator>
    [ -n "$4" ] && ! command -v "$4" >/dev/null 2>&1 && { echo "SKIP $3 ($4 fehlt)"; return; }
    rm -f "$TMP/bin"
    if "$LYXC" "$2" --target="$3" --std-path="$ROOT" -I "$TMP" -o "$TMP/bin" >"$TMP/log" 2>&1; then
        out="$($4 "$TMP/bin")"; rc=$?
        [ "$rc" = 0 ] && [ "$out" = "$(printf '4\n5\n6\n5')" ] && ok "$1 $3" || no "$1 $3 rc=$rc: $out"
    else no "$1 $3 baut nicht"; fi
}
for n in lokal fremd; do
    pruefe "$n" "$TMP/$n.lyx" x86_64 ""
    pruefe "$n" "$TMP/$n.lyx" arm64 "${QEMU_ARM64:-qemu-aarch64}"
    pruefe "$n" "$TMP/$n.lyx" riscv64 "${QEMU_RISCV64:-qemu-riscv64}"
done
# Unit nur noch als .lyu (ohne Quelle)
"$LYXC" "$TMP/ik.lyx" --compile-unit --std-path="$ROOT" -o "$TMP/ik.lyu" >"$TMP/log" 2>&1 || no "lyu baut nicht"
rm -f "$TMP/ik.lyx"
pruefe lyu "$TMP/fremd.lyx" x86_64 ""
echo "fnfeld_struct_spaeter_3790: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
