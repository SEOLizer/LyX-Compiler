#!/usr/bin/env bash
# tests/sema_menge_zahl_3839_test.sh -- #3839:
#   A. Set und Map sind Handles: als Zahl (Initialisierung, Zuweisung, Argument, Rueckgabe,
#      Operand) wird laut abgewiesen; vorher uebersetzte `var c: int64 := s;` klaglos.
#   B. s.add/s.remove/len auf einem Feld einer IMPORTIERTEN Struktur und auf einer importierten
#      Modulvariable arbeiten (vorher "len() auf einem Ausdruck ..." bzw. "undefined function 'add'").
#   C. Gegenseite: die gueltige Nutzung (Index, `in`, len, add, Cast auf int64) uebersetzt weiter.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
lehnt() { printf 'fn f(x: int64): int64 { return x; }\nfn main(): int64 { var s: Set<int64> := {1}; var m: Map<int64,int64> := {}; var c: int64 := 0; %s return 0; }\n' "$2" > "$T/$1.lyx"
  if (cd "$T" && "$LYXC" --std-path="$ROOT" $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1: angenommen"
  elif grep -q "Set<T>\|Map<K,V>" "$T/$1.log"; then ok "$1: abgewiesen"; else nok "$1: falsche Meldung: $(grep -m1 error "$T/$1.log")"; fi; }
lehnt init_set 'var q: int64 := s;'
lehnt init_map 'var q: int64 := m;'
lehnt zuw_set 'c := s;'
lehnt zuw_map 'c := m;'
lehnt arg_set 'f(s);'
lehnt arg_map 'f(m);'
lehnt op_map 'c := m + 1;'
printf 'fn g(): int64 { var m: Map<int64,int64> := {}; return m; }\nfn main(): int64 { return 0; }\n' > "$T/ret_map.lyx"
if (cd "$T" && "$LYXC" --std-path="$ROOT" ret_map.lyx -o ret_map.bin) >"$T/ret_map.log" 2>&1; then nok "ret_map: angenommen"; else ok "ret_map: abgewiesen"; fi

cat > "$T/su3839.lyx" <<'E'
unit su3839;
pub type H = struct { s: Set<int64>; };
pub var gs: Set<int64>;
pub var gm: Map<int64,int64>;
E
cat > "$T/imp.lyx" <<'E'
import su3839;
fn main(): int64 {
  var h: H;
  h.s := {1};
  h.s.add(2);
  h.s.add(3);
  h.s.remove(1);
  gs := {5};
  gs.add(6);
  gm[4] := 9;
  var n: int64 := len(h.s) * 10 + len(gs);
  if (3 in h.s) { n := n + 100; }
  return n + gm[4] - 9;
}
E
if (cd "$T" && "$LYXC" --std-path="$ROOT" -I . imp.lyx -o imp.bin) >"$T/imp.log" 2>&1; then
  (cd "$T" && ./imp.bin >/dev/null 2>&1); rc=$?
  [ "$rc" = 122 ] && ok "importiert: add/remove/len/in auf Feld und Modulvariable" || nok "importiert: rc=$rc (erwartet 122)"
else nok "importiert: uebersetzt nicht: $(grep -m1 error "$T/imp.log")"; fi

cat > "$T/gut.lyx" <<'E'
fn main(): int64 {
  var s: Set<int64> := {1, 2};
  var m: Map<int64,int64> := {};
  m[7] := 3;
  s.add(9);
  var n: int64 := len(s) + len(m) + m[7];
  if (9 in s) { n := n + 1; }
  var h: int64 := m as int64;
  return n - h * 0 - 8;
}
E
if (cd "$T" && "$LYXC" --std-path="$ROOT" gut.lyx -o gut.bin) >"$T/gut.log" 2>&1; then
  (cd "$T" && ./gut.bin >/dev/null 2>&1); rc=$?
  [ "$rc" = 0 ] && ok "gueltige Nutzung" || nok "gueltige Nutzung: rc=$rc"
else nok "gueltige Nutzung abgewiesen: $(grep -m1 error "$T/gut.log")"; fi
# Map-FELD: m[k] lesen/schreiben, len(), Zeichenketten-Schluessel und -Werte, f64, self.m,
# verschachteltes Struct -- Wert gemessen auf allen Zielen; nie zugewiesen bricht mit Meldung ab.
cat > "$T/mf.lyx" <<'E'
type S = struct { n: int64; m: Map<int64, int64>; s: Map<pchar, int64>; f: Map<int64, f64>; p: Map<int64, pchar>; };
type C = class { m: Map<pchar, int64>; fn Put(k: pchar, v: int64) { self.m[k] := v; } fn N(): int64 { return len(self.m) + self.m["ab"c]; } fn Init() { self.m := {}; } };
type O = struct { in_: S; };
fn key(): pchar { return StrConcat("a"c, "b"c); }
fn main(): int64 {
  var o: S; o.m := {}; o.s := {}; o.f := {}; o.p := {};
  var i: int64 := 0; while (i < 1000) { o.m[i] := i * 2; i += 1; }
  PrintInt(o.m[999]); PrintLn(""c); PrintInt(len(o.m)); PrintLn(""c);
  o.m[1] += 5; o.m[2] := o.m[1] + o.m[3]; PrintInt(o.m[2]); PrintLn(""c);
  o.s["ab"c] := 4; PrintInt(o.s[key()]); PrintInt(len(o.s)); PrintLn(""c);
  o.f[1] := 2.5; var v: f64 := o.f[1] * 2.0; PrintFloat(v); PrintLn(""c); PrintFloat(o.f[1]); PrintLn(""c);
  o.p[3] := "ja"c; PrintLn(o.p[3]);
  var c: C := new C(); c.Init(); c.Put("ab"c, 7); c.Put("cd"c, 1); PrintInt(c.N()); PrintLn(""c); PrintInt(c.m[key()]); PrintLn(""c);
  var w: O; w.in_.m := {}; w.in_.m[4] := 40; PrintInt(w.in_.m[4]); PrintInt(len(w.in_.m)); PrintLn(""c);
  if (5 in o.m) { PrintInt(1); } PrintLn(""c);
  return 0;
}
E
. "$ROOT/tests/lib/qemu.sh"
ERWM="$(printf '1998\n1000\n13\n41\n5.000000\n2.500000\nja\n9\n7\n401\n1')"
printf 'type S = struct { n: int64; m: Map<int64, int64>; };\nfn main(): int64 { var o: S; o.m[1] := 2; return 0; }\n' > "$T/mn.lyx"
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $1"; continue; }
  if (cd "$T" && "$LYXC" --std-path="$ROOT" --target=$1 mf.lyx -o mf) >"$T/mf.log" 2>&1; then
    got="$($q "$T/mf" 2>&1)"; [ "$got" = "$ERWM" ] && ok "$1 Map-Feld Index/len" || nok "$1 Map-Feld: $(echo "$got" | tr '\n' ' ')"
  else nok "$1 Map-Feld baut nicht: $(grep -m1 error "$T/mf.log")"; fi
  if (cd "$T" && "$LYXC" --std-path="$ROOT" --target=$1 mn.lyx -o mn) >"$T/mn.log" 2>&1; then
    got="$($q "$T/mn" 2>&1)"; rc=$?; [ $rc = 1 ] && echo "$got" | grep >/dev/null -c "Map-Feld nicht initialisiert" && ok "$1 nie zugewiesen meldet" || nok "$1 nie zugewiesen rc=$rc $got"
  else nok "$1 mn baut nicht"; fi
done
printf 'type S = class { m: Map<int64,int64>; };\nfn main(): int64 { var o: S := new S(); o.m := {1: 5}; var q: Map<int64,int64> := o.m; q[2] := 3; return q[1] + q[2]; }\n' > "$T/geb.lyx"
if (cd "$T" && "$LYXC" --std-path="$ROOT" geb.lyx -o geb.bin) >"$T/geb.log" 2>&1; then (cd "$T" && ./geb.bin); rc=$?; [ $rc = 8 ] && ok "Map-Feld ueber Variable" || nok "Map-Feld ueber Variable rc=$rc"
else nok "Map-Feld ueber Variable: $(grep -m1 error "$T/geb.log")"; fi
# `in` mit Zeichenketten-Schluessel zur Laufzeit; Felder importierter Typen; Index/len und
# Feld-Arrays im Rumpf einer importierten Unit (dort las der IR-Weg einen frisch geparsten Baum).
cat > "$T/kx.lyx" <<'E'
unit kx;
pub type R = class { a: Map<pchar, pchar>; f: Map<int64, f64>; };
E
cat > "$T/imp.lyx" <<'E'
import kx;
var gf: Map<int64, f64> := {};
fn main(): int64 {
  var o: R := new R(); o.a := {}; o.f := {};
  o.a["ab"c] := "ja"c; if (StrConcat("a"c,"b"c) in o.a) { PrintLn(o.a[StrConcat("a"c,"b"c)]); }
  o.f[1] := 2.5; var v: f64 := o.f[1] * 2.0; PrintFloat(v); PrintLn(""c);
  var l: Map<int64, f64> := {}; l[1] := 1.5; l[2] := 2; var x: f64 := l[1] * 2.0 + l[2]; PrintFloat(x); PrintLn(""c);
  gf := {}; gf[1] := 0.5; var y: f64 := gf[1] * 3.0; PrintFloat(y); PrintLn(""c);
  return 0;
}
E
cat > "$T/ku.lyx" <<'E'
unit ku;
pub fn sum(x: int64[4]): int64 { x[1] := 7; return x[0] + x[1]; }
pub type C = class { a: int64[4]; m: Map<int64,int64>; s: Map<pchar,int64>;
  fn G(): int64 { self.a[0] := 5; var r: int64 := sum(self.a); return r * 100 + self.a[1]; }
  fn H(k: int64): int64 { self.m := {}; self.m[k] := 9; return self.m[k] * 10 + len(self.m); }
  fn I(): int64 { self.s := {}; self.s["ab"c] := 4; var t: int64 := 0; if (StrConcat("a"c,"b"c) in self.s) { t := 1; } return self.s[StrConcat("a"c,"b"c)] * 10 + t; } };
E
printf 'import ku;\nfn main(): int64 { var c: C := new C(); PrintInt(c.G()); PrintLn(""c); PrintInt(c.H(3)); PrintLn(""c); PrintInt(c.I()); return 0; }\n' > "$T/rumpf.lyx"
printf 'type S = class { m: Map<int64,int64>; };\nfn main(): int64 { var o: S := new S(); if (1 in o.m) { PrintInt(1); } return 0; }\n' > "$T/inn.lyx"
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && continue
  for f in "imp $(printf 'ja\n5.000000\n3.000000\n1.500000')" "rumpf $(printf '1207\n91\n41')"; do
    n="${f%% *}"; e="${f#* }"
    if (cd "$T" && "$LYXC" --std-path="$ROOT" --target=$1 $n.lyx -o $n) >"$T/$n.log" 2>&1; then
      got="$($q "$T/$n" 2>&1)"; [ "$got" = "$e" ] && ok "$1 $n: Map-Feld" || nok "$1 $n: $(echo "$got" | tr '\n' ' ')"
    else nok "$1 $n baut nicht: $(grep -m1 error "$T/$n.log")"; fi
  done
  if (cd "$T" && "$LYXC" --std-path="$ROOT" --target=$1 inn.lyx -o inn) >"$T/inn.log" 2>&1; then
    got="$($q "$T/inn" 2>&1)"; echo "$got" | grep >/dev/null -c "Map-Feld nicht initialisiert" && ok "$1 in auf null-Feld meldet" || nok "$1 in auf null-Feld: $got"
  else nok "$1 inn baut nicht"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
