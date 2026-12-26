#!/usr/bin/env bash
# tests/vorgabe_4039_test.sh -- #4039: benannte Argumente und Vorgabewerte an
# Methoden, Konstruktoren, `Klasse.M()`, `super.M()` und in Unit-Ruempfen, auf
# x86-64, arm64 und riscv64. Gemessen werden die Werte.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
pruefe() { # name, erwartet
  local z o
  for z in x86 arm64 riscv64; do
    eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$2" ] && pass "$z: $1" || fail "$z: $1 [$o] $(grep -iE 'error|lyxc:' "$TMP/log_$z" | head -2)"
  done
}

cat > "$TMP/l.lyx" <<'LYX'
type I = interface { fn m(a: int64, b: int64 = 2); };
type C = class implements I {
  fn Create(a: int64, b: int64 = 8) { PrintLn(a * 10 + b); }
  fn m(a: int64, b: int64 = 9) { PrintLn(a * 10 + b); }
  static fn st(a: int64, b: int64 = 5) { PrintLn(a * 10 + b); }
  fn s() { self.m(1); }
  fn luecke(a: int64 = 3, b: int64 = 4) { PrintLn(a * 10 + b); }
  fn t(a: int64 = 1, s: pchar = "d", x: f64 = 1.5) { PrintLn(a); PrintLn(s); PrintLn(x); }
  fn big(a: int64, b: int64 = 2, c: int64 = 3, d: int64 = 4, e: int64 = 5, f: int64 = 6, g: int64 = 7, h: int64 = 8) { PrintLn(a*10000000+b*1000000+c*100000+d*10000+e*1000+f*100+g*10+h); }
};
type D = class extends C { fn Create() { super.Create(2); } fn m(a: int64, b: int64 = 1) { super.m(a); } };
type E = class { fn Create(a: int64 = 2, b: int64 = 3) { PrintLn(a * 10 + b); } };
fn run(i: I) { i.m(4); }
fn main(): int64 {
  var k: C := new C(1);
  var e: D := new D();
  k.m(1); k.s(); C.st(2); e.m(3); e.s(); run(k);
  k.luecke(); k.luecke(9); k.luecke(b: 3); k.luecke(b: 7, a: 1);
  k.t(s: "q"c); k.t(x: 4, a: 9); k.big(h: 1, a: 9);
  var n: E := new E(b: 7);
  var o: E := new E();
  return 0;
}
LYX
ziele_lauf "$TMP/l.lyx" --std-path="$ROOT"
pruefe "eigene Datei" "18 28 19 19 25 39 19 42 34 94 33 17 1 q 1.500000 9 d 4.000000 92345671 27 23"

cat > "$TMP/uv.lyx" <<'LYX'
unit uv;
pub type U = class {
  fn Create(a: int64, b: int64 = 8) { PrintLn(a * 10 + b); }
  fn m(a: int64, b: int64 = 6, c: f64 = 2.5) { PrintLn(a * 10 + b); PrintLn(c); }
  static fn st(a: int64 = 1, b: int64 = 5) { PrintLn(a * 10 + b); }
};
fn fr(a: int64, b: int64) { PrintLn(a * 10 + b); }
pub fn drin() {
  fr(b: 2, a: 1);
  var u: U := new U(b: 2, a: 1); u.m(c: 7, a: 4, b: 6); U.st(b: 9, a: 1);
  var v: U := new U(5); v.m(2); U.st();
}
LYX
cat > "$TMP/g.lyx" <<'LYX'
import uv;
type S = class extends U { fn Create() { super.Create(b: 4, a: 3); } };
fn main(): int64 {
  drin();
  var u: U := new U(1); u.m(1); U.st(2);
  var s: S := new S(); s.m(3, 4, 5);
  return 0;
}
LYX
ziele_lauf "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP"
pruefe "Unit-Rumpf und importierte Klasse" "12 12 46 7.000000 19 58 26 2.500000 15 18 16 2.500000 25 34 34 5.000000"

# Vorgaben importierter Parameter nach einer Wandlung (int an f64), Ganzzahl-
# Vorgabe an f64; geordneter Aufruf im Argument eines geordneten Aufrufs.
cat > "$TMP/uw.lyx" <<'LYX'
unit uw;
pub type W = class {
  fn Create(a: int64 = 1, c: f64 = 2) { PrintLn(a); PrintLn(c); }
  fn k(a: f64, b: int64 = 6) { PrintLn(a); PrintLn(b); }
  fn c(a: int64, c: f64 = 1) { PrintLn(a); PrintLn(c); }
};
LYX
printf 'import uw;\nfn main(): int64 { var u: W := new W(); u.k(3); u.c(5); var v: W := new W(4); return 0; }\n' > "$TMP/w.lyx"
ziele_lauf "$TMP/w.lyx" --std-path="$ROOT" -I "$TMP"
pruefe "importierte Vorgaben mit Wandlung" "1 2.000000 3.000000 6 5 1.000000 4 2.000000"
cat > "$TMP/o.lyx" <<'LYX'
type C = class {
  virtual fn g(a: int64 = 1, b: int64 = 2): int64 { return a * 10 + b; }
  fn t(x: int64 = 5, y: int64 = 3, z: int64 = 4) { PrintLn(x); PrintLn(y); PrintLn(z); }
};
fn fr(x: int64 = 5, y: int64 = 3, z: int64 = 4) { PrintLn(x); PrintLn(y); PrintLn(z); }
fn gg(a: int64 = 1, b: int64 = 2): int64 { var i: int64 := 0; while i < 1 { i := i + 1; } return a * 10 + b; }
fn main(): int64 { var c: C := new C(); c.t(x: c.g(b: 1), z: 9); fr(x: gg(b: 1), z: 9); return 0; }
LYX
ziele_lauf "$TMP/o.lyx" --std-path="$ROOT"
pruefe "Luecke im Argument einer Luecke" "11 3 9 11 3 9"

# #4039(c): Luecken an importierten Methoden und Konstruktoren.
cat > "$TMP/ul.lyx" <<'LYX'
unit ul;
pub type W = class {
  fn Create(a: int64 = 1, c: f64 = 2) { PrintLn(a); PrintLn(c); }
  fn k(a: int64 = 1, b: f64 = 2.5, d: int64 = 4) { PrintLn(a); PrintLn(b); PrintLn(d); }
  fn m(a: int64, b: f64 = 1, c: int64 = 3) { PrintLn(a); PrintLn(b); PrintLn(c); }
  static fn s(a: int64 = 1, b: int64 = 2) { PrintLn(a * 10 + b); }
  fn p(a: int64 = 1, t: pchar = "x"c) { PrintLn(t); }
  fn q(a: int64 = 1, b: int64 = 2, c: int64 = 3, d: int64 = 4, e: int64 = 5, f: int64 = 6, h: pchar = "h7"c) { PrintLn(f); PrintLn(h); }
};
pub type V = class extends W { };
LYX
printf 'import ul;\nfn main(): int64 { var w: W := new W(c: 7); w.p(); w.p(t: "y"c); w.q(c: 1); w.k(b: 9); w.k(d: 6, a: 4); w.m(c: 8, a: 2); w.m(a: 2, b: 5); var v: V := new V(); v.k(b: 3); W.s(b: 9); return 0; }\n' > "$TMP/l.lyx"
ziele_lauf "$TMP/l.lyx" --std-path="$ROOT" -I "$TMP"
pruefe "Luecken an importierten Methoden" "1 7.000000 x y 6 h7 1 9.000000 4 4 2.500000 6 2 1.000000 8 2 5.000000 3 1 2.000000 1 3.000000 4 19"
# Pflichtparameter in der Luecke bleibt ein Fehler; Typen werden an lokalen
# Methoden und ueber eine Luecke nach NAMEN geprueft.
weist() { # name, meldung, quelle
  printf '%s\n' "$3" > "$TMP/n.lyx"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n" > "$TMP/n.log" 2>&1; then echo "FAIL $1: angenommen"; FAIL=1
  elif grep -qF -- "$2" "$TMP/n.log"; then echo "PASS $1"
  else echo "FAIL $1: $(grep -m1 -i error "$TMP/n.log")"; FAIL=1; fi
}
weist "Pflichtparameter fehlt (importiert)" "Parameter ohne Argument" 'import ul; fn main(): int64 { var w: W := new W(); w.m(c: 2); return 0; }'
weist "importiert, Name ueber Luecke" "falschem Typ" 'import ul; fn main(): int64 { var w: W := new W(); w.p(t: 5); return 0; }'
weist "static einer lokalen Klasse" "pchar erwartet, int64 gegeben" 'type C = class { static fn t(s: pchar) { } }; fn main(): int64 { C.t(5); return 0; }'
weist "fremdes Struct an lokaler Methode" "anderer benannter Typ" 'type S = struct { q: int64; }; type U = struct { s: pchar; }; type C = class { fn u(v: S) { } }; fn main(): int64 { var c: C := new C(); var v: U; c.u(v); return 0; }'
weist "pchar-Parameter einer lokalen Methode" "pchar erwartet, int64 gegeben" 'type C = class { fn t(a: int64, s: pchar) { PrintLn(s); } }; fn main(): int64 { var c: C := new C(); c.t(1, 5); return 0; }'
weist "pchar-Parameter eines Konstruktors" "pchar erwartet, int64 gegeben" 'type C = class { fn Create(s: pchar) { PrintLn(s); } }; fn main(): int64 { var c: C := new C(5); return 0; }'
weist "freie Funktion, Name ueber Luecke" "Argument" 'fn t(a: int64 = 1, s: pchar = "x"c) { PrintLn(s); } fn main(): int64 { t(s: 5); return 0; }'
printf 'fn t(a: f64 = 1.5, s: pchar = "x"c, z: int64 = 2) { PrintLn(a); PrintLn(s); PrintLn(z); }\ntype C = class { fn t(a: int64 = 1, s: pchar = "y"c) { PrintLn(a); PrintLn(s); } };\nfn main(): int64 { t(z: 5); t(s: "q"c); var c: C := new C(); c.t(s: "r"c); return 0; }\n' > "$TMP/ok.lyx"
ziele_lauf "$TMP/ok.lyx" --std-path="$ROOT"
pruefe "passende Typen ueber eine Luecke" "1.500000 x 5 1.500000 q 2 1 r"

# Unit nur als .lyu: Vorgaben kennt der IR-Aufruf nicht -- vorher still Muell.
mkdir "$TMP/v"
printf 'unit vl;\npub type W = class { fn k(a: int64 = 1, e: pchar = "x"c) { PrintLn(a); PrintLn(e); } };\n' > "$TMP/v/vl.lyx"
(cd "$TMP/v" && "$LYXC" vl.lyx --compile-unit --target=arm64 --std-path="$ROOT" -o vl.lyu) > "$TMP/n.log" 2>&1; rm "$TMP/v/vl.lyx"
printf 'import vl;\nfn main(): int64 { var w: W := new W(); w.k(2); return 0; }\n' > "$TMP/v/m.lyx"
if (cd "$TMP/v" && "$LYXC" m.lyx --target=arm64 -I . --std-path="$ROOT" -o p) > "$TMP/n.log" 2>&1; then echo "FAIL .lyu ohne Quelle: angenommen"; FAIL=1
elif grep -q "aus einer .lyu ohne Quelle" "$TMP/n.log"; then echo "PASS .lyu ohne Quelle weist fehlende Argumente ab"
else echo "FAIL .lyu ohne Quelle: $(grep -m1 -i error "$TMP/n.log")"; FAIL=1; fi

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
