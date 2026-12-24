#!/usr/bin/env bash
# tests/sammlung_reste_3838_test.sh — #3838: `for x in S` / `for k, v in m` ueber
# Felder, `self`, Aufruf- und Methodenergebnisse, Teilbereiche, Typaliase,
# mehrdimensionale Arrays und importierte Globale. Gemessen wird die AUSGABE auf
# x86-64 (-O0/-O2), arm64 und riscv64; `rufe` zaehlt, dass ein Aufruf EINMAL laeuft.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/b.lyx" <<'EOT'
unit b;
pub type P = struct { a: int64; s: pchar; };
pub type L = array<pchar>;
pub var gi: [3]int64;
pub var gf: array<f64>;
pub var gs: array<pchar>;
pub var gp: array<P>;
pub var gm: Map<int64, pchar>;
pub fn initB(): int64 {
  gi[0] := 1; gi[1] := 2; gi[2] := 3;
  push(gf, 1.5); push(gf, 2.5);
  push(gs, "x"c); push(gs, "yz"c);
  var p: P; p.a := 4; p.s := "p"c; push(gp, p);
  gm := {5: "five"c};
  return 0;
}
EOT
cat > "$TMP/a.lyx" <<'EOT'
unit a;
import b;
pub fn inA(): int64 {
  var s: int64 := 0;
  for x in gi { s := s * 10 + x; }
  for y in gs { s := s * 10 + StrLen(y); }
  return s;
}
EOT
cat > "$TMP/m.lyx" <<'EOT'
import b;
import a;
import std.ansicht;
type L = array<pchar>;
type A4 = int64[4];
type H = struct { fs: [3]int64; st: array<pchar>; m: Map<int64, int64>; };
var rufe: int64 := 0;
fn mk(): array<f64> { rufe := rufe + 1; var r: array<f64>; push(r, 1.25); push(r, 2.25); return r; }
fn mkM(): Map<int64, int64> { rufe := rufe + 1; var m: Map<int64, int64>; m[3] := 30; return m; }
type C = class {
  items: array<int64>;
  g: H;
  fn Summe(): int64 {
    var s: int64 := 0;
    for x in self.items { s := s + x; }
    for p in self.g.st { PrintStr(p); }
    return s;
  }
  fn Werte(): array<int64> { return self.items; }
};

type B = class { basis: array<int64>; };
type E = class extends B {
  fn S(): int64 { var s: int64 := 0; for x in self.basis { s := s + x; } return s; }
};
type S = struct { v: array<int64>;
  fn Q(): int64 { var s: int64 := 0; for x in self.v { s := s + x; } return s; } };
var gmod: [2]int64;
fn par(a: array<int64>, ref r: array<int64>): int64 {
  var s: int64 := 0;
  for x in a { s := s + x; }
  for x in r { s := s + x; }
  return s;
}
fn weitere() {
  var q: array<int64>; push(q, 40); push(q, 2); var e: E := new E(); e.basis := q; PrintInt(e.S());
  var st: S; push(st.v, 9); PrintInt(st.Q());
  gmod[0] := 3; for x in gmod { PrintInt(x); }
  let lt: array<int64> := [8]; for x in lt { PrintInt(x); }
  static st2: [1]int64; for x in st2 { PrintInt(x); }
  var a: array<int64>; push(a, 1); var r: array<int64>; push(r, 2); PrintInt(par(a, r));
  for y in mk()[0..1] { PrintFloat(y); }
  PrintInt(rufe);
  var teil: [4]int64; teil[3] := 6; var v: Ansicht<int64> := teil[2..3]; for x in v { PrintInt(x); }
  var pair: array<H>; var h: H; push(h.st, "k"c); push(pair, h);
  var i: int64 := 0; for s in pair[i].st { PrintStr(s); i := i + 1; }
  PrintLn(""c);
}
fn importe() {
  initB();
  for x in gi { PrintInt(x); }
  for f in gf { PrintFloat(f); }
  for s in gs { PrintStr(s); PrintInt(StrLen(s)); }
  for p in gp { PrintInt(p.a); PrintStr(p.s); }
  var l: L; push(l, "al"c); for t in l { PrintStr(t); PrintInt(StrLen(t)); }
  PrintInt(inA());
  PrintLn(""c);
}
fn main(): int64 {
  importe();
  weitere();
  var h: H; h.fs[0] := 4; h.fs[1] := 5; h.fs[2] := 6; push(h.st, "a"c); push(h.st, "b"c);
  for x in h.fs { if (x == 5) { continue; } PrintInt(x); }
  for s in h.st { PrintStr(s); }
  h.m := {1: 10};
  for k, v in h.m { PrintInt(k + v); }
  PrintLn(""c);
  for y in mk() { PrintFloat(y); }
  PrintInt(rufe);
  for k, v in mkM() { PrintInt(k + v); }
  PrintInt(rufe); PrintLn(""c);
  var c: C := new C(); push(c.items, 7); push(c.items, 8); push(c.g.st, "q"c);
  PrintInt(c.Summe());
  for x in c.Werte() { PrintInt(x); }
  for p in c.g.st { PrintStr(p); }
  PrintLn(""c);
  var l: L; push(l, "lx"c); for p in l { PrintStr(p); }
  var a4: A4; a4[1] := 1; a4[2] := 2; a4[3] := 3; for x in a4 { PrintInt(x); }
  var lo: int64 := 1;
  for x in a4[lo..lo+1] { PrintInt(x); lo := 3; }
  for x in a4[3..2] { PrintStr("X"c); }
  PrintLn(""c);
  var two: [2][3]int64; two[0][0] := 1; two[1][2] := 7;
  for row in two { for z in row { PrintInt(z); } row[2] := 9; PrintStr("/"c); }
  PrintInt(two[0][2]);
  for z in two[1] { PrintInt(z); }
  var dd: array<array<int64>>; var r1: array<int64>; push(r1, 3); push(dd, r1); push(dd, r1);
  for row in dd { for z in row { PrintInt(z); } }
  PrintLn(""c);
  return 0;
}
EOT
SOLL=$'1231.5000002.500000x1yz24pal212312\n429308031.2500002.250000106k\n46ab11\n1.2500002.2500002333\nq1578q\nlx012312\n100/007/000733'

for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" --target="$t" $opt -o "$TMP/m.bin" > "$TMP/c.log" 2>&1; then
    bad "$t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(timeout 20 $q "$TMP/m.bin")
  if [ "$got" = "$SOLL" ]; then ok "$t $opt"; else bad "$t $opt: '$got'"; fi
done

meldet() { # name, erwarteter Text, quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"; rm -f "$TMP/n.bin"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "$1: uebersetzt"
  elif grep -qF "$2" "$TMP/c.log"; then ok "$1"
  else bad "$1: $(grep -im1 error "$TMP/c.log")"; fi
}
H='type H = struct { a: array<int64>; m: Map<int64,int64>; f: [2]int64; };
fn mk(): [2]int64 { var r: [2]int64; return r; }
fn main(): int64 { var h: H; var d: array<array<int64>>; var i: int64 := 0;'
meldet feld-push "push/pop auf das durchlaufene Array" "$H for x in h.a { push(h.a, x); } return 0; }"
meldet teilbereich-push "push/pop auf das durchlaufene Array" "$H var v: array<int64>; for x in v[0..1] { push(v, x); } return 0; }"
meldet feld-neu "nicht neu zugewiesen" "$H for x in h.a { var q: array<int64>; h.a := q; } return 0; }"
meldet fester-index "Basis oder Index" "$H var t: [2][2]int64; for x in t[i] { i := 1; } return 0; }"
meldet map-wachsen "sonst kann die Map wachsen" "$H for k, v in h.m { h.m[9] := 1; } return 0; }"
# `for x in mk()` mit Ergebnis [N]T geht seit #4016: tests/sammlung_import_4016_test.sh.
meldet kein-array "Array vom Typ T[N]" "$H for x in i { } return 0; }"
meldet unbekannt "undefined symbol 'nixda'" 'import b;
fn main(): int64 { for x in nixda { } return 0; }'
meldet fremd-kein-array "?elem" 'import b;
fn main(): int64 { for x in initB { } return 0; }'

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
