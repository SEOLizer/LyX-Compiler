#!/usr/bin/env bash
# tests/meta_ox_pmx_exit_test.sh -- OX/PMX-Kreuzung: gueltige Eltern liefern
# gueltige Kinder, kaputte Eltern scheitern laut (rc 1) und haengen nicht
# (Issue #2850). Jeder Fall ist ein eigenes Lyx-Programm; gemessen werden
# Exit-Code (rc) und Ausgabe, mit Zeitdeckel.
#   OX/PMX gueltig: 500 Elternpaare, jedes Kind ist eine Permutation -> rc 0
#   OX kaputt (Dublette im Elternteil) -> rc 1, Meldung "OX: Kind ist keine Permutation"
#   PMX kaputt (Dublette im Elternteil) -> rc 1, Meldung "PMX: Kind ist keine Permutation"
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0; CHECKS=0

case_run() {
  local name="$1" want_rc="$2" want_out="$3"
  cat > "$T/$name.lyx"
  CHECKS=$((CHECKS+1))
  ( cd "$ROOT" && ulimit -v 4000000 && timeout 240 "$LYXC" --std-path="$ROOT" "$T/$name.lyx" -o "$T/$name" ) >"$T/$name.build" 2>&1
  if [ $? -ne 0 ]; then echo "FAIL $name: Uebersetzung"; FAILS=$((FAILS+1)); return; fi
  ( ulimit -v 4000000; timeout 60 "$T/$name" ) >"$T/$name.out" 2>&1; local rc=$?
  if [ "$rc" -ne "$want_rc" ]; then
    echo "FAIL $name: rc=$rc, erwartet $want_rc"; FAILS=$((FAILS+1)); return
  fi
  if [ -n "$want_out" ] && ! grep -Eq -- "$want_out" "$T/$name.out"; then
    echo "FAIL $name: Ausgabe passt nicht zu '$want_out'"; FAILS=$((FAILS+1)); return
  fi
}

HDR='unit main;
import std.meta.genetic;
import std.meta.problem;
import std.alloc;
import std.prob;

fn Perm(p: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { poke64(p + i * 8, i); i := i + 1; }
  var j: int64 := n - 1;
  while (j > 0) {
    var k: int64 = ProbRandInt(0, j);
    var t: int64 = peek64(p + j * 8);
    poke64(p + j * 8, peek64(p + k * 8));
    poke64(p + k * 8, t);
    j := j - 1;
  }
}

fn Valid(c: int64, n: int64): bool {
  var seen: int64 = alloc(n * 8);
  var i: int64 := 0;
  while (i < n) { poke64(seen + i * 8, 0); i := i + 1; }
  i := 0;
  while (i < n) {
    var v: int64 = peek64(c + i * 8);
    if (v < 0 || v >= n) { return false; }
    if (peek64(seen + v * 8) != 0) { return false; }
    poke64(seen + v * 8, 1);
    i := i + 1;
  }
  return true;
}'

case_run ox_gueltig 0 'OX gueltig: 500 von 500' <<LYXSRC
$HDR
fn main(): int64 {
  var n: int64 = 9;
  var h: int64 = MetaProblemNew(n * 8);
  var pa: int64 = alloc(n * 8);
  var pb: int64 = alloc(n * 8);
  var c: int64 = alloc(n * 8);
  var ok: int64 := 0;
  ProbSeed(4);
  var t: int64 := 0;
  while (t < 500) {
    Perm(pa, n); Perm(pb, n);
    MetaGaCrossoverOrderOx(pa, pb, c, h);
    if (Valid(c, n)) { ok := ok + 1; }
    t := t + 1;
  }
  PrintStr("OX gueltig: "c); PrintInt(ok); PrintStr(" von 500\\n"c);
  return 0;
}
LYXSRC

case_run pmx_gueltig 0 'PMX gueltig: 500 von 500' <<LYXSRC
$HDR
fn main(): int64 {
  var n: int64 = 9;
  var h: int64 = MetaProblemNew(n * 8);
  var pa: int64 = alloc(n * 8);
  var pb: int64 = alloc(n * 8);
  var c: int64 = alloc(n * 8);
  var ok: int64 := 0;
  ProbSeed(5);
  var t: int64 := 0;
  while (t < 500) {
    Perm(pa, n); Perm(pb, n);
    MetaGaCrossoverPmx(pa, pb, c, h);
    if (Valid(c, n)) { ok := ok + 1; }
    t := t + 1;
  }
  PrintStr("PMX gueltig: "c); PrintInt(ok); PrintStr(" von 500\\n"c);
  return 0;
}
LYXSRC

case_run ox_kaputt 1 'OX: Kind ist keine Permutation' <<LYXSRC
$HDR
fn main(): int64 {
  var n: int64 = 9;
  var h: int64 = MetaProblemNew(n * 8);
  var pa: int64 = alloc(n * 8);
  var pb: int64 = alloc(n * 8);
  var c: int64 = alloc(n * 8);
  var t: int64 := 0;
  while (t < 200) {
    Perm(pa, n); Perm(pb, n);
    poke64(pb + 8, peek64(pb));
    MetaGaCrossoverOrderOx(pa, pb, c, h);
    t := t + 1;
  }
  PrintStr("kein Abbruch\\n"c);
  return 0;
}
LYXSRC

case_run pmx_kaputt 1 'PMX: Kind ist keine Permutation' <<LYXSRC
$HDR
fn main(): int64 {
  var n: int64 = 9;
  var h: int64 = MetaProblemNew(n * 8);
  var pa: int64 = alloc(n * 8);
  var pb: int64 = alloc(n * 8);
  var c: int64 = alloc(n * 8);
  var t: int64 := 0;
  while (t < 200) {
    Perm(pa, n); Perm(pb, n);
    poke64(pa + 8, peek64(pa));
    MetaGaCrossoverPmx(pa, pb, c, h);
    t := t + 1;
  }
  PrintStr("kein Abbruch\\n"c);
  return 0;
}
LYXSRC

echo "meta_ox_pmx_exit: $((CHECKS-FAILS))/$CHECKS Faelle bestanden"
[ "$FAILS" -eq 0 ]
