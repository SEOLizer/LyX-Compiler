#!/usr/bin/env bash
# tests/unit_grenze_4041_test.sh -- #4041: gegen vorkompilierte .lyu (ohne
# Quelle): private Ueberschreibung in einer fremden Unit, `pub con` mit
# bool/char/Enum-Typ, Tupel-Rueckgabe. arm64/riscv64 (IR im .lyu); die
# Konstanten auch auf x86-64 mit --with-objcode.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
mkdir "$TMP/s"
cat > "$TMP/s/a.lyx" <<'LYX'
unit a;
pub type I = interface { fn v(): int64; };
pub type A = class { virtual fn w(k: int64): int64 { return k + 1; } };
pub fn virt(x: A): int64 { return x.w(10); }
pub fn ruf(i: I): int64 { return i.v(); }
LYX
# private Klassen: mit privaten Feldtypen, Namensgleichheit ueber drei Dateien
cat > "$TMP/s/b.lyx" <<'LYX'
unit b;
import a;
type F = struct { q: int64; };
type Kk = class { z: int64; };
type P0 = class extends A { override fn w(k: int64): int64 { return 999; } };
type P = class extends P0 { s: F; k: Kk;
  override fn w(k: int64): int64 { return 1000; }
  fn hilf(f: F, k: Kk): F { var r: F; return r; }
};
type J = class implements I { fn v(): int64 { return 77; } };
pub fn mkP(): A { return new P() as A; }
pub fn mkI(): I { return new J(); }
pub type R0 = class extends A { };
pub fn mkR0(): A { return new R0() as A; }
LYX
cat > "$TMP/s/e.lyx" <<'LYX'
unit e;
import a;
type P = class extends A { override fn w(k: int64): int64 { return 2000; } };
pub fn mkQ(): A { return new P() as A; }
pub enum E { Rot, Gruen, Blau }
pub con K: E := E.Gruen;
pub con B: bool := true;
pub con C: char := 'x';
pub con F: f64 := -1.5;
con H: f64 := 0.5;
pub con G: f64 := 2.0 * 1.25;
pub con L: f64 := (G + 1) / H - F;
con D: f64 := 3;
pub con X: f64 := D / 2 + 0.5;
pub con M: f64 := -F;
pub type T = class { fn t(a: int64): [int64, int64] { return (a, a + 1); } };
pub fn paar(a: int64): [int64, int64] { return (a, a * 2); }
LYX
cat > "$TMP/s/m.lyx" <<'LYX'
import a;
import b;
import e;
type P = class extends A { override fn w(k: int64): int64 { return 3000; } };
type J = class { x: int64; };
fn main(): int64 {
  PrintLn(virt(mkP())); PrintLn(virt(mkQ())); PrintLn(virt(new P() as A)); PrintLn(ruf(mkI()));
  var j: J := new J(); j.x := 5; PrintLn(j.x);
  var p: A := mkP(); PrintLn(p.w(1));
  PrintLn(F); PrintLn(G); PrintLn(L); PrintLn(X); PrintLn(M); PrintLn(K); PrintLn(B); PrintLn(C); if K == E.Gruen { PrintLn(1); }
  PrintLn(virt(mkR0()));
  var t: T := new T(); var q, r := t.t(5); PrintLn(q); PrintLn(r);
  var s, u := paar(7); PrintLn(s); PrintLn(u);
  return 0;
}
LYX
W="1000 2000 3000 77 5 1000 -1.500000 2.500000 8.500000 2.000000 1.500000 1 true 120 1 11 5 6 7 14"
for t in arm64 riscv64; do
  q="$QEMU_ARM64"; [ $t = riscv64 ] && q="$QEMU_RISCV64"
  mkdir "$TMP/$t"; cp "$TMP"/s/*.lyx "$TMP/$t/"
  for u in a b e; do
    (cd "$TMP/$t" && "$LYXC" $u.lyx --compile-unit --target=$t -I . --std-path="$ROOT" -o $u.lyu) > "$TMP/c.log" 2>&1 || fail "$t: $u.lyu $(grep -iE 'error|lyxc:' "$TMP/c.log" | head -3)"
  done
  rm "$TMP/$t/a.lyx" "$TMP/$t/b.lyx" "$TMP/$t/e.lyx"
  (cd "$TMP/$t" && "$LYXC" m.lyx --target=$t -I . --std-path="$ROOT" -o p) > "$TMP/c.log" 2>&1
  o="$(cd "$TMP/$t" && timeout 20 "$q" ./p | tr '\n' ' ')"
  [ "${o% }" = "$W" ] && pass "$t: .lyu" || fail "$t: [$o] $(grep -iE 'error|lyxc:' "$TMP/c.log" | head -3)"
done
# x86-64 mit Objektcode: derselbe Satz. Brach beim Uebersetzen von b ab
# ("Datenzeiger auf Code vor dem Schnitt": leerer Elternplatz der VMT).
mkdir "$TMP/o"; cp "$TMP"/s/*.lyx "$TMP/o/"
for u in a b e; do
  (cd "$TMP/o" && "$LYXC" $u.lyx --compile-unit --with-objcode -I . --std-path="$ROOT" -o $u.lyu) > "$TMP/c.log" 2>&1 || fail "x86: $u.lyu $(grep -iE 'error|lyxc:' "$TMP/c.log" | head -3)"
done
rm "$TMP/o/a.lyx" "$TMP/o/b.lyx" "$TMP/o/e.lyx"
(cd "$TMP/o" && "$LYXC" m.lyx -I . --std-path="$ROOT" -o p) > "$TMP/c.log" 2>&1
o="$(cd "$TMP/o" && timeout 20 ./p | tr '\n' ' ')"
[ "${o% }" = "$W" ] && pass "x86: .lyu mit Objektcode" || fail "x86: [$o] $(grep -iE 'error|lyxc:' "$TMP/c.log" | head -3)"
# Als Quelle: private Klasse OHNE eigene Methoden, gleichnamig im Programm --
# die Basis verteilte in den Rumpf der Klasse des Programms (5 5 statt 11 5).
# Nicht als .lyu und nicht x86-64: dort bricht schon der Uebersetzer ab.
mkdir "$TMP/q"; cp "$TMP/s/a.lyx" "$TMP/q/"
printf 'unit r;\nimport a;\ntype R = class extends A { };\npub fn mkR(): A { return new R() as A; }\n' > "$TMP/q/r.lyx"
printf 'import a;\nimport r;\ntype R = class extends A { override fn w(k: int64): int64 { return 5; } };\nfn main(): int64 { PrintLn(virt(mkR())); PrintLn(virt(new R() as A)); return 0; }\n' > "$TMP/q/m.lyx"
for t in arm64 riscv64; do
  q="$QEMU_ARM64"; [ $t = riscv64 ] && q="$QEMU_RISCV64"
  (cd "$TMP/q" && "$LYXC" m.lyx --target=$t -I . --std-path="$ROOT" -o p) > "$TMP/c.log" 2>&1
  o="$(cd "$TMP/q" && timeout 20 "$q" ./p | tr '\n' ' ')"
  [ "${o% }" = "11 5" ] && pass "$t: methodenlose private Klasse" || fail "$t: [$o] $(grep -iE 'error|lyxc:' "$TMP/c.log" | head -3)"
  rm -f "$TMP/q/p"
done

# x86-64: Konstanten mit Typ aus einer .lyu mit Objektcode
mkdir "$TMP/x"
printf 'unit k;\npub enum E { Rot, Gruen, Blau }\npub con K: E := E.Gruen;\npub con B: bool := true;\npub con C: char := '"'x'"';\npub fn f(): int64 { return 1; }\n' > "$TMP/x/k.lyx"
printf 'import k;\nfn main(): int64 { PrintLn(K); PrintLn(B); PrintLn(C); PrintLn(f()); return 0; }\n' > "$TMP/x/m.lyx"
(cd "$TMP/x" && "$LYXC" k.lyx --compile-unit --with-objcode --std-path="$ROOT" -o k.lyu) > "$TMP/c.log" 2>&1
rm "$TMP/x/k.lyx"
(cd "$TMP/x" && "$LYXC" m.lyx -I . --std-path="$ROOT" -o p) >> "$TMP/c.log" 2>&1
o="$(cd "$TMP/x" && timeout 20 ./p | tr '\n' ' ')"
[ "${o% }" = "1 true 120 1" ] && pass "x86: Konstanten aus .lyu mit Objektcode" || fail "x86: [$o] $(grep -iE 'error' "$TMP/c.log" | head -3)"
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
