#!/usr/bin/env bash
# tests/inline_elem_arg_3812_test.sh -- #3812: `f(a[i])` mit inline liegendem Klassen-Element.
# Legt die Funktion den Parameter ab, haengt der Zeiger nach push in der Luft (vorher rc 139)
# -> abgewiesen. Lesen und Aendern ueber den Parameter bleiben (Wert gemessen), ebenso die
# kopierenden Ablagen (push, Array-Element, Literal).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
K='type K = class { a: int64; b: int64; };
var g: K;
type H = class { k: K; };'
M='fn main(): int64 { var xs: array<K>; var k: K := new K(); k.a := 5; push(xs, k); %s return 0; }'
quelle() { { echo "$K"; echo "$1"; printf "$M\n" "$2"; } > "$TMP/$3.lyx"; }
nein() {   # <name> <funktionen> <aufruf>
  quelle "$2" "$3" "$1"
  if "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -o "$TMP/$1" >"$TMP/$1.log" 2>&1; then no "$1 angenommen"
  elif grep -q '#3812' "$TMP/$1.log"; then ok "$1 abgewiesen"; else no "$1: $(grep -m1 error "$TMP/$1.log")"; fi
}
nein global  'fn f(k: K) { g := k; }' 'f(xs[0]);'
nein feld    'fn f(h: H, k: K) { h.k := k; }' 'var h: H := new H(); f(h, xs[0]);'
nein zurueck 'fn f(k: K): K { return k; }' 'var z: K := f(xs[0]);'
nein kopie   'fn f(k: K) { var z: K := k; g := z; }' 'f(xs[0]);'
nein weiter  'fn s(k: K) { g := k; } fn f(k: K) { s(k); }' 'f(xs[0]);'
nein zuweisen 'fn f(k: K) { var z: K := new K(); z := k; g := z; }' 'f(xs[0]);'
nein cast    'fn f(k: K) { g := k as K; }' 'f(xs[0]);'
nein liste   'type L = class { v: K; fn add(k: K) { self.v := k; } }; fn f(k: K) { var l: L := new L(); l.add(k); }' 'f(xs[0]);'
nein methode 'type C = class { fn f(k: K) { g := k; } };' 'var c: C := new C(); c.f(xs[0]);'
quelle 'fn lies(k: K): int64 { return k.a; }
fn setz(k: K) { k.a := 9; }
fn legAb(k: K) { var ys: array<K>; push(ys, k); var zs: K[2]; zs[0] := k; if (lies(k) == 0) { setz(k); } }
fn rek(k: K, n: int64): int64 { if (n > 0) { return rek(k, n - 1); } return k.a; }' \
  'setz(xs[0]); legAb(xs[0]); PrintInt(lies(xs[0])); PrintInt(rek(xs[0], 3)); var ys: array<K>; push(ys, xs[0]); ys[0] := xs[0]; var l: array<K> := [xs[0]]; xs[0].a := 1; PrintInt(ys[0].a); PrintInt(l[0].a);' gut
if "$LYXC" "$TMP/gut.lyx" --std-path="$ROOT" -o "$TMP/gut" >"$TMP/gut.log" 2>&1; then
  out="$("$TMP/gut" 2>&1)"; [ "$out" = 9999 ] && ok "Lesen/Aendern/Kopieren" || no "gut: $out"
else no "gut abgewiesen: $(grep -m1 error "$TMP/gut.log")"; fi
. "$ROOT/tests/lib/qemu.sh"
for z in "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z
  command -v "$2" >/dev/null 2>&1 || { echo "SKIP $1"; continue; }
  if "$LYXC" "$TMP/gut.lyx" --target=$1 --std-path="$ROOT" -o "$TMP/gz" >"$TMP/gz.log" 2>&1; then
    out="$("$2" "$TMP/gz" 2>&1)"; [ "$out" = 9999 ] && ok "$1 Lesen/Aendern/Kopieren" || no "$1 gut: $out"
  else no "$1 gut abgewiesen: $(grep -m1 error "$TMP/gz.log")"; fi
done
# `var z: K := h.arr[i]` kopiert auch bei FELD-Arrays (vorher Alias ins Array, obwohl die Meldung
# diese Form empfiehlt): Feld eines Structs und `self.arr`, alle Ziele.
cat > "$TMP/fk.lyx" <<'LYX'
type K = class { a: int64; b: int64; };
type H = struct { arr: array<K>; };
type O = class { arr: array<K>; fn g(): int64 { var z: K := self.arr[0]; self.arr[0].a := 40; return z.a; } };
fn main(): int64 { var h: H; var k: K := new K(); k.a := 5; push(h.arr, k); var z: K := h.arr[0]; h.arr[0].a := 9; PrintInt(z.a); var o: O := new O(); push(o.arr, k); PrintInt(o.g()); PrintInt(o.arr[0].a); return 0; }
LYX
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $1"; continue; }
  if "$LYXC" "$TMP/fk.lyx" --target=$1 --std-path="$ROOT" -o "$TMP/fk" >"$TMP/fk.log" 2>&1; then
    out="$($q "$TMP/fk" 2>&1)"; [ "$out" = 5540 ] && ok "$1 Feld-Array-Kopie" || no "$1 Feld-Array-Kopie: $out"
  else no "$1 Feld-Array-Kopie baut nicht: $(grep -m1 error "$TMP/fk.log")"; fi
done
echo "inline_elem_arg_3812: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
