#!/usr/bin/env bash
# tests/finally_tupel_3601_test.sh — #3601: Tupelrueckgabe in try mit finally (x86-64).
#
# Der finally-Rumpf ruft Funktionen. Das zweite Element der Tupelrueckgabe lebt
# in rdx; der Unwind ueber den try-Block sicherte nur rax, also kam hinter dem
# finally der Wert 1 statt 9. Misst den WERT der Rueckgabe, nicht das Bauen.
# Nur x86-64: die IR-Ziele weisen return durch finally laut ab (#3159).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# Programm A: Tupel in try/finally, der Rumpf ruft Funktionen (auch mit Tupel).
cat > "$TMP/a.lyx" <<'LYX'
unit main;
fn h(x: int64): int64 { return x * 10; }
fn q(x: int64): (int64, int64) { return (x + 1, x + 2); }
fn f1(n: int64): (int64, int64) {
  try { return (7, 9); } finally { var z: int64 := h(n); PrintInt(z); PrintStr(" "); }
}
fn f2(n: int64): (int64, int64) {
  try { return (7, 9); } finally { var a, b := q(n); PrintInt(a + b); PrintStr(" "); }
}
fn f3(n: int64): (int64, int64) {
  try { return (n, n + 1); } finally { var z: int64 := 100 / (n + 1); PrintInt(z); PrintStr(" "); }
}
fn main(): int64 {
  var a, b := f1(3); PrintInt(a); PrintStr(" "); PrintInt(b); PrintStr("|");
  var c, d := f2(4); PrintInt(c); PrintStr(" "); PrintInt(d); PrintStr("|");
  var e, k := f3(9); PrintInt(e); PrintStr(" "); PrintInt(k); PrintStr("\n"c);
  return 0;
}
LYX
SOLL_A='30 7 9|11 7 9|10 9 10'

# Programm B: f64 im finally, catch mit finally, Tupel aus dem finally-Rumpf.
cat > "$TMP/b.lyx" <<'LYX'
unit main;
fn sq(x: f64): f64 { return x * x; }
fn h(x: int64): int64 { return x * 10; }
fn q2(x: int64): (int64, int64) { return (x, x * 3); }
fn f1(n: int64): (f64, int64) {
  try { return (2.5, 9); } finally { var z: f64 := sq(1.5); PrintF64(z); PrintStr(" "); PrintInt(h(n)); PrintStr(" "); }
}
fn f2(n: int64): f64 {
  try { return 3.25; } finally { var z: f64 := sq(2.0); PrintF64(z); PrintStr(" "); }
}
fn f3(n: int64): (int64, int64) {
  try { throw n; } catch (e: int64) { return (e, e + 1); } finally { PrintInt(h(n)); PrintStr(" "); }
}
fn f4(n: int64): (int64, int64) {
  try { return (7, 9); } finally { var a, b := q2(n); PrintInt(a + b); PrintStr(" "); }
}
fn main(): int64 {
  var a, b := f1(3); PrintF64(a); PrintStr(" "); PrintInt(b); PrintStr("|");
  var c: f64 := f2(1); PrintF64(c); PrintStr("|");
  var d, e := f3(4); PrintInt(d); PrintStr(" "); PrintInt(e); PrintStr("|");
  var g, k := f4(5); PrintInt(g); PrintStr(" "); PrintInt(k); PrintStr("\n"c);
  return 0;
}
LYX
SOLL_B=$'2.250000\n 30 2.500000\n 9|4.000000\n 3.250000\n|40 4 5|20 7 9'

# $1 Name, $2 Programm, $3 Sollausgabe, $4 Optionen (leer oder -O2)
pruefe() {
  local name="$1" src="$2" soll="$3" opt="${4:-}"
  if ! "$LYXC" $opt --std-path="$ROOT" "$src" -o "$TMP/bin" >"$TMP/log" 2>&1; then
    echo "FAIL #3601 $name: uebersetzt nicht ($(grep -m1 -i error "$TMP/log"))"; FAIL=$((FAIL+1)); return
  fi
  local ist; ist="$(timeout 20 "$TMP/bin" 2>&1)"
  if [ "$ist" = "$soll" ]; then
    echo "PASS #3601 $name: $(echo "$ist" | tr '\n' '~')"; PASS=$((PASS+1))
  else
    echo "FAIL #3601 $name: [$ist] statt [$soll]"; FAIL=$((FAIL+1))
  fi
}

pruefe "A Tupel in try/finally" "$TMP/a.lyx" "$SOLL_A"
pruefe "A Tupel in try/finally -O2" "$TMP/a.lyx" "$SOLL_A" -O2
pruefe "B f64 und catch im finally" "$TMP/b.lyx" "$SOLL_B"
pruefe "B f64 und catch im finally -O2" "$TMP/b.lyx" "$SOLL_B" -O2
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
