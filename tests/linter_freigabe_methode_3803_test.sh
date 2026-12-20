#!/usr/bin/env bash
# tests/linter_freigabe_methode_3803_test.sh -- #3803: W038/W039 auch ueber
# Methoden mit feststehendem Ziel (nicht virtual, Klasse ohne Basisklasse).
# Gegenseite: virtual/override, Basisklasse, fremder Typ, nicht freigebende
# Methode schweigen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/f.lyx" <<'L'
import src.std.alloc;

type K = class {
  x: int64;
  fn Weg(p: int64) { free(p, 8); }
  fn Behalte(p: int64) { var z: int64 := peek64(p); }
  fn Kette(p: int64) { self.Weg(p); }
  virtual fn Virt(p: int64) { free(p, 8); }
  fn ImSelbst() {
    var e: int64 := alloc(8);
    self.Weg(e);
    free(e, 8);
  }
};

type S = struct {
  y: int64;
  fn Los(p: int64) { free(p, 8); }
};

type B = class { fn Weg(p: int64) { var z: int64 := peek64(p); } };
type D = class extends B { fn Ab(p: int64) { free(p, 8); } };

fn Local() {
  var o: K := new K();
  var a: int64 := alloc(8);
  o.Weg(a);
  free(a, 8);
}
fn Param(o: K) {
  var b: int64 := alloc(8);
  o.Kette(b);
  var z: int64 := peek64(b);
}
fn Struktur() {
  var s: S;
  var c: int64 := alloc(8);
  s.Los(c);
  free(c, 8);
}
fn Statisch() {
  var f: int64 := alloc(8);
  K.Weg(f);
  free(f, 8);
}
fn Still(o: K, p: B, d: D) {
  var g: int64 := alloc(8);
  o.Behalte(g);
  o.Virt(g);
  p.Weg(g);
  d.Ab(g);
  free(g, 8);
}

fn main(): int64 { return 0; }
L
out="$("$LYXC" --std-path="$ROOT" --lint-only --warn-all "$T/f.lyx" 2>&1)"
has() { if printf '%s\n' "$out" | grep -qF -- "$1"; then ok "$2"; else no "$2"; printf '%s\n' "$out" | grep -E 'W03[89]|rror'; fi; }
has "W038 double free of 'e'" "self.Weg in der Methode"
has "W038 double free of 'a'" "Local vom Klassentyp"
has "W039 use after free of 'b' (freed by call of 'Kette')" "Parameter, Kette ueber self"
has "W038 double free of 'c'" "struct-Methode"
has "W038 double free of 'f'" "Aufruf ueber den Klassennamen"
if printf '%s\n' "$out" | grep -qE "W03[89].*'g'"; then no "Gegenseite: Meldung zu 'g'"; else ok "virtual, fremder Typ, Basisklasse, ohne free: still"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
