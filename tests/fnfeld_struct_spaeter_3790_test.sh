#!/usr/bin/env bash
# tests/fnfeld_struct_spaeter_3790_test.sh — #3790: fn-Feld mit Struct-Rueckgabe,
# Struct erst NACH der Klasse deklariert (auch aus einer importierten Unit). Die
# Groesse stand beim Layout-Bau noch nicht fest (0): x86 rief ohne Rueckgabeplatz.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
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
    PrintLn(r.a); PrintLn(r.b); PrintLn(r.c); PrintLn(o.n);
    return 0;
}'
printf '%s\n%s\n' "$TYPEN" "$RUMPF" > "$TMP/lokal.lyx"
printf 'unit ik;\n%s\n' "${TYPEN//type /pub type }" > "$TMP/ik.lyx"
printf 'import ik;\n%s\n' "$RUMPF" > "$TMP/fremd.lyx"

for n in lokal fremd; do
    if "$LYXC" "$TMP/$n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/bin" >"$TMP/log" 2>&1; then
        out="$("$TMP/bin")"; rc=$?
        [ "$rc" = 0 ] && [ "$out" = "$(printf '4\n5\n6\n5')" ] && ok "$n" || no "$n rc=$rc: $out"
        rm -f "$TMP/bin"
    else no "$n baut nicht"; fi
done
echo "fnfeld_struct_spaeter_3790: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
