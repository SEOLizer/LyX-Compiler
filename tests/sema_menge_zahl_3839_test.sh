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
# Map-FELD: Index und len() werden klar abgewiesen (vorher Codegen-Abbruch bzw. SIGSEGV auf arm64/riscv),
# auch fuer arm64; ueber eine Variable gebunden geht es (Wert gemessen).
fld() { printf 'type S = class { m: Map<int64,int64>; };\nfn main(): int64 { var o: S := new S(); o.m := {1: 5}; %s return 0; }\n' "$2" > "$T/$1.lyx"
  for z in x86_64 arm64; do
    if (cd "$T" && "$LYXC" --std-path="$ROOT" --target=$z $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1 $z: angenommen"
    elif grep -q "Map-Feld" "$T/$1.log"; then ok "$1 $z: abgewiesen"; else nok "$1 $z: falsche Meldung: $(grep -m1 error "$T/$1.log")"; fi
  done; }
fld feld_lesen 'PrintInt(o.m[1]);'
fld feld_schreiben 'o.m[2] := 3;'
fld feld_len 'PrintInt(len(o.m));'
printf 'type S = class { m: Map<int64,int64>; };\nfn main(): int64 { var o: S := new S(); o.m := {1: 5}; var q: Map<int64,int64> := o.m; q[2] := 3; return q[1] + q[2]; }\n' > "$T/geb.lyx"
if (cd "$T" && "$LYXC" --std-path="$ROOT" geb.lyx -o geb.bin) >"$T/geb.log" 2>&1; then (cd "$T" && ./geb.bin); rc=$?; [ $rc = 8 ] && ok "Map-Feld ueber Variable" || nok "Map-Feld ueber Variable rc=$rc"
else nok "Map-Feld ueber Variable: $(grep -m1 error "$T/geb.log")"; fi
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
