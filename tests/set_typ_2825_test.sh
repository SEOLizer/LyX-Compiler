#!/usr/bin/env bash
# #2825: Set<T> -- Werte und Wirkung auf x86-64, arm64 und riscv64.
# Vor dem Fix: `unknown type in var decl 'Set'`.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok() { echo "PASS $1"; P=$((P+1)); }
no() { echo "FAIL $1: $2"; F=$((F+1)); }

cat > "$TMP/s.lyx" <<'E'
import std.io;
enum Color { Red, Green, Blue };
type B = struct { s: Set<int64>; };
var g: Set<int64>;
var gl: Set<int64> := {4, 4, 5};
fn fill(s: Set<int64>): int64 { s.add(100); return len(s); }
fn mk(): Set<int64> { var r: Set<int64> := {9}; return r; }
type C = class {
  t: Set<int64>;
  fn Run(): int64 { self.t := {1}; self.t.add(2); return len(self.t); }
};
fn p(v: int64) { PrintInt(v); PrintStr(" "); }
fn main(): int64 {
  var s: Set<int64>;
  p(len(s)); p(1 in s);
  p(s.add(1)); p(s.add(1)); s.add(2);
  p(len(s)); p(1 in s); p(3 in s);
  p(s.remove(1)); p(s.remove(1)); p(len(s)); p(1 in s); p(2 in s);
  var t: Set<int64> := {1, 2, 2, 3};
  p(len(t));
  var e: Set<int64> := {};
  p(len(e));
  var u := {7, 7, 8}; p(len(u)); u.add(1); p(len(u));
  g.add(3); p(len(g)); p(3 in g); p(len(gl));
  p(fill(t)); p(100 in t);
  var m: Set<int64> := mk(); p(9 in m);
  var b: B; b.s := {5, 6}; b.s.add(7); p(len(b.s)); p(7 in b.s); p(b.s.remove(5)); p(5 in b.s);
  var c: C := new C(); p(c.Run());
  var col: Set<Color>; col.add(Color.Blue); p(Color.Blue in col); p(Color.Red in col);
  var bo: Set<bool>; bo.add(true); p(true in bo); p(false in bo);
  PrintStr("\n");
  // Zufallsprobe gegen Referenzfeld: viele Kollisionen, Wachstum, Entfernen
  var r: Set<int64>;
  var ref: [256]int64;
  var x: int64 := 12345;
  var fehler: int64 := 0;
  var n: int64 := 0;
  for i := 0 to 20000 {
    x := (x * 1103515245 + 12345) % 2147483648;
    var k: int64 := (x >> 7) % 256;
    var key: int64 := k * 64 - 4096;
    if ((x >> 20) % 2 == 0) {
      r.add(key);
      if (ref[k] == 0) { ref[k] := 1; n := n + 1; }
    } else {
      var w: int64 := 0;
      if (r.remove(key)) { w := 1; }
      if (w != ref[k]) { fehler := fehler + 1; }
      if (ref[k] == 1) { ref[k] := 0; n := n - 1; }
    }
    if (len(r) != n) { fehler := fehler + 1; }
    if (i % 100 == 0) {
      for q := 0 to 255 {
        var h: int64 := 0;
        if (q * 64 - 4096 in r) { h := 1; }
        if (h != ref[q]) { fehler := fehler + 1; }
      }
    }
  }
  p(n); p(fehler); PrintStr("\n");
  return 0;
}
E
SOLL='0 0 1 0 2 1 0 1 0 1 0 1 3 0 2 3 1 1 2 4 1 1 3 1 1 0 2 1 0 1 0 
139 0 '
lauf() { # ziel, emulator
  if [ -n "$2" ] && ! command -v "$2" >/dev/null 2>&1; then echo "SKIP $1: kein $2"; return; fi
  rm -f "$TMP/s"
  "$LYXC" "$TMP/s.lyx" --std-path="$ROOT" --target="$1" -o "$TMP/s" >"$TMP/log" 2>&1 || { no "$1" "uebersetzt nicht: $(grep -m1 error "$TMP/log")"; return; }
  got="$(timeout 60 $2 "$TMP/s")"; rc=$?
  if [ "$rc" = 0 ] && [ "$got" = "$SOLL" ]; then ok "$1"; else no "$1" "rc=$rc '$got'"; fi
}
lauf x86_64 ""
lauf arm64 ${QEMU_ARM64:-qemu-fehlt}
lauf riscv64 ${QEMU_RISCV64:-qemu-fehlt}

# Menge ueber Unitgrenzen: Rueckgabe, Parameter, importierte Modulvariable.
mkdir -p "$TMP/u"
cat > "$TMP/u/sv.lyx" <<'E'
unit u.sv;
pub type H = struct { s: Set<int64>; };
pub var glob: Set<int64>;
pub fn Mk(): Set<int64> { var r: Set<int64> := {1,2}; return r; }
pub fn Cnt(s: Set<int64>): int64 { s.add(9); return len(s); }
E
cat > "$TMP/imp.lyx" <<'E'
import u.sv;
fn main(): int64 {
  var s: Set<int64> := Mk();
  var t: Set<int64>;
  t := Mk();
  t := glob;
  var u: Set<int64>;
  u.add(5);
  return len(s) * 100 + Cnt(s) * 10 + len(t) + len(u);
}
E
( cd "$TMP" && "$LYXC" imp.lyx --std-path="$ROOT" -o imp >log 2>&1 && timeout 20 ./imp ); rc=$?
# len(s)=2, Cnt=3, t=glob=leer, u=1
[ "$rc" = 231 ] && ok "unit" || no "unit" "rc=$rc $(grep -m1 error "$TMP/log")"

abw() { # marke, rumpf, text
  printf '%s\n' "$2" > "$TMP/n.lyx"; rm -f "$TMP/n"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n" >"$TMP/log" 2>&1; then no "$1" "angenommen"
  elif [ ! -e "$TMP/n" ] && grep -qF -- "$3" "$TMP/log"; then ok "$1"
  else no "$1" "$(grep -m1 error "$TMP/log")"; fi
}
M='fn main(): int64 { var s: Set<int64>;'
abw pchar 'fn main(): int64 { var s: Set<pchar>; return 0; }' "T muss ganzzahlig"
abw struct 'type A = struct { x: int64; }; fn main(): int64 { var s: Set<A>; return 0; }' "T muss ganzzahlig"
abw ohne-t 'fn main(): int64 { var s: Set; return 0; }' "unknown type"
abw init-zahl 'fn main(): int64 { var s: Set<int64> := 5; return 0; }' "erwartet wird"
abw init-map 'fn main(): int64 { var s: Set<int64> := {1: 2}; return 0; }' "erwartet wird"
abw init-text 'fn main(): int64 { var s: Set<int64> := {"a"}; return 0; }' "das Element muss"
abw add-text "$M s.add(\"a\"); return 0; }" "das Element muss"
abw in-text "$M if (\"a\" in s) {} return 0; }" "das Element muss"
abw methode "$M s.clear(); return 0; }" "nur add(x) und remove(x)"
abw index "$M s[1] := 0; return 0; }" "hat keinen Index"
abw wcet-in '@wcet(10) fn main(): int64 { var s: Set<int64>; if (1 in s) {} return 0; }' "nicht nachweisbar"
abw wcet-add '@wcet(10) fn main(): int64 { var s: Set<int64>; s.add(1); return 0; }' "nicht nachweisbar"

abw wcet-gleichname '@wcet(10) fn add(x: int64): int64 { return x; } @wcet(20) fn main(): int64 { var s: Set<int64>; s.add(1); return 0; }' "keine Schranke"

wert() { # marke, quelle, rc, text, [ziel, emulator]
  if [ -n "$6" ] && ! command -v "$6" >/dev/null 2>&1; then echo "SKIP $1: kein $6"; return; fi
  printf '%s\n' "$2" > "$TMP/n.lyx"; rm -f "$TMP/n"
  "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" --target="${5:-x86_64}" -o "$TMP/n" >"$TMP/log" 2>&1 || { no "$1" "$(grep -m1 error "$TMP/log")"; return; }
  got="$(timeout 20 $6 "$TMP/n" 2>&1)"; rc=$?
  if [ "$rc" = "$3" ] && [ "$got" = "$4" ]; then ok "$1"; else no "$1" "rc=$rc '$got'"; fi
}
F1='type B = struct { s: Set<int64>; }; fn main(): int64 { var b: B;'
for z in "x86_64 " "arm64 ${QEMU_ARM64:-qemu-fehlt}" "riscv ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  wert "leer-add-$1" "$F1 b.s.add(1); return 0; }" 1 "Set<T> nicht initialisiert" "$1" "$2"
  wert "leer-len-$1" "$F1 return len(b.s); }" 1 "Set<T> nicht initialisiert" "$1" "$2"
  wert "leer-in-$1" "$F1 if (1 in b.s) {} return 0; }" 1 "Set<T> nicht initialisiert" "$1" "$2"
done
wert im-array 'fn main(): int64 { var a: array<Set<int64>> := [{1}, {2,3}]; a[1].add(4); return len(a[1]) * 10 + len(a[0]); }' 31 ""
wert im-mapwert 'fn main(): int64 { var m: Map<int64, Set<int64>>; m[1] := {5,6}; m[1].add(7); if (!(9 in m[1])) { return len(m[1]); } return 0; }' 3 ""

if command -v as >/dev/null 2>&1; then
  as --64 -o "$TMP/set.o" "$ROOT/tools/set_remove_x86.s" && objcopy -O binary --only-section=.text "$TMP/set.o" "$TMP/set.bin"
  soll="$(od -An -v -tx1 "$TMP/set.bin" | tr -d ' \n')"
  ist="$(sed -n '/fn cg_setOp(/,/^  }$/p' "$ROOT/src/codegen_x86.lyx" | sed -n '/CG_H_MAP_SET/,$p' | sed -n '/^      return;$/,$p' \
        | grep -o 'cg_e8(0x[0-9A-F][0-9A-F])' | sed 's/.*0x//;s/)//' | tr -d '\n' | tr 'A-F' 'a-f')"
  [ "$soll" = "$ist" ] && ok "remove-bytes" || no "remove-bytes" "Quelle und Codegen weichen ab"
else echo "SKIP remove-bytes: kein as"; fi

for e in 'if (a == b) {}' 'var c: int64 := a + b;' 'if (a <= b) {}' 'var c: int64 := a | b;' 'if (!a) {}' 'if (a) {}' 'while (a) {}'; do
  abw "operator: $e" "$M var a: Set<int64> := {1}; var b: Set<int64> := {1}; $e return 0; }" "kein Operator und keine Bedingung"
done
wert operator-gegen 'fn main(): int64 { var s: Set<int64> := {1,2}; if (!(9 in s) && len(s) == 2 && 1 in s && 2 in s) { if (s != null) { return 7; } } return 0; }' 7 ""

echo "set_typ_2825: $P PASS, $F FAIL"
[ "$F" -eq 0 ]
