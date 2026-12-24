#!/usr/bin/env bash
# tests/sammlung_import_4016_test.sh — #4016: `for` ueber Felder und Ergebnisse
# importierter Typen, generische Klassen, mehrdimensionale Zeilen aus Feldern und
# importierten Globalen, Aufrufergebnis [N]T. Ausgabe auf x86-64 (-O0/-O2),
# arm64 und riscv64.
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

cat > "$TMP/u.lyx" <<'EOT'
unit u;
pub type S = struct { d: array<int64>; f: [3]int64; m: [2][2]int64; };
pub type K = class { d: array<int64>;
  fn Get(): array<int64> { return self.d; }
  fn Fest(): [2]int64 { var r: [2]int64; r[0] := 5; r[1] := 6; return r; } };
pub type Box<T> = class { items: array<T>; };
pub var gmd: [2][2]int64;
pub fn mk(): array<int64> { var r: array<int64>; push(r, 1); push(r, 2); return r; }
pub fn mkf(): [2]int64 { var r: [2]int64; r[0] := 7; r[1] := 8; return r; }
pub type M = struct { mp: Map<int64, int64>; };
pub fn mk2(): [2][2]int64 { var r: [2][2]int64; r[0][0] := 1; r[1][1] := 2; return r; }
pub type L = array<int64>;
pub fn mkm(): Map<int64, int64> { var m: Map<int64, int64>; m[4] := 40; return m; }
EOT
cat > "$TMP/m.lyx" <<'EOT'
import u;
type G<T> = class { v: array<T>; fn V(): array<T> { return self.v; } fn S(): int64 { var s: int64 := 0; for x in self.v { s := s + 1; } return s; } };
fn lf(): [2]int64 { var r: [2]int64; r[0] := 3; r[1] := 4; return r; }
fn feld() {
  var s: S; push(s.d, 1); push(s.d, 2); for x in s.d { PrintInt(x); }
  s.f[0] := 1; s.f[2] := 3; for x in s.f { PrintInt(x); }
  s.m[1][1] := 4; for r in s.m { for x in r { PrintInt(x); } }
  for x in s.d[1..1] { PrintInt(x); }
  var a: array<S>; push(a, s); for x in a[0].d { PrintInt(x); }
  var mm: M; mm.mp := {1: 2}; for k, v in mm.mp { PrintInt(k + v); }
  PrintStr("|"c);
}
fn aufrufe() {
  for x in mk() { PrintInt(x); }
  var k: K := new K(); push(k.d, 9); for x in k.Get() { PrintInt(x); } for x in k.d { PrintInt(x); }
  for x in k.Fest() { PrintInt(x); }
  for x in mkf() { PrintInt(x); }
  for x in lf() { PrintInt(x); }
  for k2, v in mkm() { PrintInt(k2 + v); }
  for r in mk2() { for x in r { PrintInt(x); } }
  PrintStr("|"c);
}
fn main(): int64 {
  feld(); aufrufe();
  var b: Box<int64> := new Box<int64>(); push(b.items, 5); for x in b.items { PrintInt(x); }
  var g: G<int64> := new G<int64>(); push(g.v, 6); for x in g.v { PrintInt(x); } for x in g.V() { PrintInt(x); } PrintInt(g.S());
  gmd[1][0] := 3; for r in gmd { for x in r { PrintInt(x); } }
  PrintLn(""c); return 0;
}
EOT
SOLL="1210300042123|1299567834441002|56610030"
for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" --target="$t" $opt -o "$TMP/m.bin" > "$TMP/c.log" 2>&1; then
    bad "$t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(ulimit -v 4000000; timeout 20 $q "$TMP/m.bin" 2>&1)
  if [ "$got" = "$SOLL" ]; then ok "$t $opt"; else bad "$t $opt: '$got'"; fi
done

# Zeilen importierter [N][M]-Globaler und -Felder als Wert: eine KOPIE, nicht
# die Adresse (vorher Muell bzw. SIGSEGV).
cat > "$TMP/zu.lyx" <<'EOT'
unit zu;
pub type S = struct { f: [2]int64; m: [2][2]int64; };
pub var gmd: [2][2]int64;
pub var g1: [2]int64;
pub var gs: S;
EOT
cat > "$TMP/z.lyx" <<'EOT'
import zu;
type H = struct { f: [2]int64; };
fn main(): int64 {
  gmd[1][0] := 3; gmd[1][1] := 4;
  var r: [2]int64 := gmd[1]; PrintInt(r[0]); PrintInt(r[1]); r[0] := 9; PrintInt(gmd[1][0]);
  var q: [2]int64; q := gmd[1]; PrintInt(q[1]);
  var s: S; s.m[1][0] := 5; var t: [2]int64 := s.m[1]; PrintInt(t[0]);
  gs.m[1][0] := 6; var u: [2]int64 := gs.m[1]; PrintInt(u[0]);
  var h: H; h.f := gmd[1]; PrintInt(h.f[0]);
  s.f := gmd[1]; PrintInt(s.f[1]);
  h.f[0] := 8; g1 := h.f; h.f[0] := 1; PrintInt(g1[0]);
  var i: int64 := 1; var v: [2]int64 := gmd[i]; PrintInt(v[0]);
  g1[0] := 5; var w: [2]int64 := g1; w[0] := 1; PrintInt(g1[0]);
  var y: [2]int64; y := g1; y[0] := 2; PrintInt(g1[0]);
  g1 := y; y[0] := 6; PrintInt(g1[0]);
  PrintLn(""c); return 0;
}
EOT
for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP zeilen $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/z.lyx" --std-path="$ROOT" -I "$TMP" --target="$t" $opt -o "$TMP/z.bin" > "$TMP/c.log" 2>&1; then
    bad "zeilen $t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(ulimit -v 4000000; timeout 20 $q "$TMP/z.bin" 2>&1)
  if [ "$got" = "3434563483552" ]; then ok "zeilen $t $opt"; else bad "zeilen $t $opt: '$got'"; fi
done

meldet() { # name, erwarteter Text, quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "$1: uebersetzt"
  elif grep -qF "$2" "$TMP/c.log"; then ok "$1"
  else bad "$1: $(grep -im1 error "$TMP/c.log")"; fi
}
meldet ganz-2d-import "laesst sich nicht kopieren" 'import zu; fn main(): int64 { var y: [2][2]int64 := gmd; return 0; }'
meldet unbekanntes-feld "unknown field 'nix'" 'import u; fn main(): int64 { var s: S; for x in s.nix { } return 0; }'
meldet feld-push "push/pop auf das durchlaufene Array" 'import u; fn main(): int64 { var s: S; for x in s.d { push(s.d, x); } return 0; }'
meldet kein-array "for ... in" 'import u; fn main(): int64 { var k: K := new K(); for x in k { } return 0; }'

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
