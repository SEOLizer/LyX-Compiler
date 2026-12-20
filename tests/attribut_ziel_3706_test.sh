#!/usr/bin/env bash
# tests/attribut_ziel_3706_test.sh — #3706: ein Attribut an einem Ziel, an dem
# es nicht wirkt, wird abgewiesen (Name, Ziel, Zeile). Eigene Orakeltabelle.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# bau QUELLE -> rc, Meldungen in $TMP/aus
bau() { printf '%s\n' "$1" > "$TMP/p.lyx"
  (cd "$ROOT" && ulimit -v 8000000 && timeout 60 "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p") >"$TMP/aus" 2>&1; }

M='fn main(): int64 { return 0; }'
# nein NAME ATTR ZEILE QUELLE (%A = Attribut, steht in Zeile ZEILE)
nein() {
  local q="${4//%A/$2}" name="${2%%(*}"
  if bau "$q"; then nok "$1 $2: angenommen"; return; fi
  if grep -qF "line $3: $name gilt nur fuer" "$TMP/aus" && grep -q 'nicht fuer .*(#3706)' "$TMP/aus"; then ok
  else nok "$1 $2: falsche Meldung: $(grep -m1 -i error "$TMP/aus")"; fi
}
# ja NAME ATTR QUELLE
ja() { if bau "${3//%A/$2}"; then ok; else nok "$1 $2: abgewiesen: $(grep -m2 -i error "$TMP/aus")"; fi; }

ALIAS="unit t;
%A
type P = pchar;
$M"
# Die Liste aus dem Issue, am type-Alias.
for a in '@fastpath' '@redundant' '@align(16)' '@dal(A)' '@wcet(1)' '@stack_limit(64)' '@flight_crit' \
         '@export' '@big_endian' '@little_endian' '@packed' '@volatile' '@jni(class="a.B", method="m")' '@critical' \
         '@capabilities([process.exit])' '@uses_caller_cap([process.exit])' '@cap(process.exit)' \
         '@integrity(mode: scrubbed)'; do
  nein alias "$a" 3 "unit t;
con K: int64 := 1;
%A type P = pchar;
$M"
done
# @energy/@cpu als ERSTES Attribut sind Anweisungen (ebnf.md), in der Kette nicht.
nein kette '@cpu(avx2)' 2 "unit t;
@critical %A fn F() {}
$M"
nein alias-pub '@energy(1)' 2 "unit t;
pub %A type P = pchar;
$M"

# Je Zielart eine Negativsonde.
nein struct '@export' 2 "unit t;
%A struct S { a: int64; }
$M"
nein struct '@big_endian' 2 "unit t;
%A struct S { a: int64; }
$M"
ja struct '@little_endian' "unit t;
%A struct S { a: int64; }
$M"
ja klassenfeld '@little_endian' "unit t;
type C = class {
  %A a: int32;
};
$M"
nein klassenfeld '@big_endian' 3 "unit t;
type C = class {
  %A a: int32;
};
$M"
nein import-cap '@cap(system.exit)' 1 "%A
import std.io;
$M"
nein enum '@packed' 2 "unit t;
%A enum E { A, B }
$M"
nein con '@capabilities([process.exit])' 2 "unit t;
%A con K: int64 := 1;
$M"
nein var '@dal(A)' 2 "unit t;
%A var g: int64 := 0;
$M"
nein fn '@packed' 2 "unit t;
%A fn F() {}
$M"
nein fn '@fastpath' 2 "unit t;
%A fn F() {}
$M"
nein class '@packed' 2 "unit t;
%A type C = class { a: int64; };
$M"
for a in '@dal(A)' '@stack_limit(64)' '@energy(1)' '@jni(class="a.B", method="m")' '@export'; do
  nein methode "$a" 4 "unit t;
type C = class {
  a: int64;
  %A fn G(): int64 { return 1; }
};
$M"
done
nein feld '@critical' 3 "unit t;
type C = class {
  %A a: int64;
};
$M"
for a in '@packed' '@capabilities([process.exit])' '@export'; do
  nein geschachtelt "$a" 3 "unit t;
fn main(): int64 {
  %A fn G(): int64 { return 1; }
  return G() - 1;
}"
done
nein wenn-block '@packed' 3 "unit t;
@if (1 == 1) {
  %A fn F() {}
}
$M"

# Im @if-Block traegt der Parser diese nicht weiter.
for a in '@dal(A)' '@stack_limit(16)' '@wcet(5)' '@integrity(mode: software_lockstep)'; do
  if bau "unit t;
@if (1 == 1) {
  $a fn F() {}
}
$M"; then nok "wenn-block $a: angenommen"
  elif grep -q "line 3: .*in einem @if-Block nicht umgesetzt" "$TMP/aus"; then ok
  else nok "wenn-block $a: $(grep -m1 -i error "$TMP/aus")"; fi
done

# Gegenprobe: am zulaessigen Ziel.
FN="unit t;
%A
fn F(): int64 { return 1; }
$M"
for a in '@export' '@dal(E)' '@critical' '@wcet(5)' '@stack_limit(256)' '@flight_crit' '@energy(2)' \
         '@jni(class="a.B", method="m")' '@integrity(mode: software_lockstep)'; do ja fn "$a" "$FN"; done
ja struct '@packed' "unit t;
%A struct S { a: int8; b: int64; }
$M"
ja type-struct '@packed' "unit t;
%A type S = struct { a: int8; b: int64; };
$M"
for a in '@volatile' '@redundant' '@align(16)'; do
  ja var "$a" "unit t;
%A var g: int64 := 0;
$M"
done
ja klasse '@capabilities([process.exit])' "unit t;
%A type C = class { a: int64; };
$M"
ja unit-kopf '@description("x") @author("y")' "%A
unit t;
$M"
ja beschreibend '@version("1")' "unit t;
%A con K: int64 := 1;
$M"
ja capability-unit '@capabilities([process.exit])' "%A
unit t;
$M"
for a in '@wcet(5)' '@flight_crit' '@integrity(mode: software_lockstep)' '@critical'; do
  ja methode "$a" "unit t;
type C = class {
  a: int64;
  %A fn G(): int64 { return 1; }
};
$M"
done
for a in '@stack_limit(256)' '@wcet(5)' '@energy(2)'; do
  ja geschachtelt "$a" "unit t;
fn main(): int64 {
  %A fn G(): int64 { return 1; }
  return G() - 1;
}"
done
ja direktive '@energy(1);' "$ALIAS"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
