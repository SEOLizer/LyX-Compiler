#!/usr/bin/env bash
# tests/speicherregionen_lokal_4021_test.sh -- #4021: lokale Variablen in Speicherregionen.
# Zulaessig, wo die Funktion nie zweimal zugleich laeuft (main, private Helfer nur von dort).
# Gemessen: Lage in der Region, Neuanfang bei jedem Durchlauf; alles andere wird abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
printf 'region SRAM size=32768\nregion ROM size=4096 ro\n' > "$TMP/p.txt"
ZIELE="linux"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv64"

cat > "$TMP/a.lyx" <<'LYX'
unit main;
var erst: int64 region SRAM := 1;
var basis: int64 := 0;
var draussen: int64 := 0;
fn innen(k: int64): int64 {
  var u: int64 region SRAM := k;
  if (@u - basis < 0 || @u - basis >= 32768) { draussen := 1; }
  u := u + 1;
  return u;
}
fn mitte(k: int64): int64 { return innen(k) + innen(k + 1); }
fn main(): int64 {
  basis := @erst;
  var i: int64 := 0;
  var summe: int64 := 0;
  while (i < 3) {
    var t: int64 region SRAM := 5;
    t := t + i;
    summe := summe + t;
    i := i + 1;
  }
  @redundant var r: int64 region SRAM := 40;
  var w: int8 region SRAM := 100;
  r := r + 2;
  if (@r - basis < 0 || @r - basis >= 32768) { return 1; }
  if (summe != 18) { return 2; }
  if (mitte(10) != 23) { return 3; }
  if (draussen != 0) { return 4; }
  if (r != 42 || w != 100) { return 5; }
  return 0;
}
LYX
for z in $ZIELE; do
  run=""; [ $z = arm64 ] && run="$QEMU_ARM64"; [ $z = riscv64 ] && run="$QEMU_RISCV64"
  if "$LYXC" --std-path="$ROOT" --target=$z --speicherprofil="$TMP/p.txt" "$TMP/a.lyx" -o "$TMP/a.$z" >"$TMP/cc" 2>&1; then
    ( ulimit -v 2000000; timeout 30 $run "$TMP/a.$z" ); rc=$?
    [ $rc = 0 ] && ok "$z lage-und-neuanfang" || no "$z lage-und-neuanfang" "Pruefung $rc"
  else no "$z lage-und-neuanfang" "$(grep -i error "$TMP/cc" | head -2)"; fi
done

weg() {   # NAME MELDUNG QUELLE
  printf 'unit main;\n%s\n' "$3" > "$TMP/$1.lyx"
  if "$LYXC" --std-path="$ROOT" --target=linux --speicherprofil="$TMP/p.txt" "$TMP/$1.lyx" -o "$TMP/$1.bin" >"$TMP/cc" 2>&1; then no "$1" "uebersetzt"
  elif grep -q "$2" "$TMP/cc"; then ok "$1"; else no "$1" "$(grep -i error "$TMP/cc" | head -2)"; fi
}
V='var x: int64 region SRAM := 1;'
weg rekursion "zweites Mal" "fn f(k: int64): int64 { $V if (k > 0) { return f(k - 1); } return x; } fn main(): int64 { return f(1); }"
weg wechselseitig "zweites Mal" "fn f(k: int64): int64 { $V return g(k) + x; } fn g(k: int64): int64 { if (k > 0) { return f(k - 1); } return 0; } fn main(): int64 { return f(1); }"
weg funktionswert "zweites Mal" "fn f(): int64 { $V return x; } fn main(): int64 { var p: int64 := f as int64; return f(); }"
weg oeffentlich "zweites Mal" "pub fn f(): int64 { $V return x; } fn main(): int64 { return f(); }"
weg ungerufen "zweites Mal" "fn f(): int64 { $V return x; } fn main(): int64 { return 0; }"
weg aus-rekursion "zweites Mal" "fn f(): int64 { $V return x; } fn g(k: int64): int64 { if (k > 0) { return g(k - 1); } return f(); } fn main(): int64 { return g(2); }"
weg ausserhalb "hinter der Deklaration" "fn main(): int64 { if (true) { $V } return x; }"
weg doppelt "Name muss" "var x: int64 := 0; fn main(): int64 { $V return x; }"
weg zweimal "Name muss" "fn f(): int64 { $V return x; } fn main(): int64 { $V return x + f(); }"
weg ohne-wert "Anfangswert" "fn main(): int64 { var x: int64 region SRAM; return 0; }"
weg aggregat "einzelne Werte" "fn main(): int64 { var x: [2]int64 region SRAM := [1, 2]; return 0; }"
weg ro "schreibgeschuetzt" "fn main(): int64 { var x: int64 region ROM := 1; return x; }"
weg methode "nur an Modulvariablen" "type K = class { fn m(): int64 { $V return x; } }; fn main(): int64 { return 0; }"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
