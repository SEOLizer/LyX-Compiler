#!/usr/bin/env bash
# tests/methoden_argtypen_4068_test.sh -- #4068: Methodenargumente der Hauptdatei
# pruefen wie die freier Funktionen (Typ und Einheiten-Dimension), je Empfaengerform.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
H='dim L; dim G; utype M: L = 1; utype Kg: G = 1;
type Basis = class { fn b(a: int64): void { PrintLn(a); } };
type K = class extends Basis {
  fn Create(a: int64) { }
  fn m(a: int64): void { PrintLn(a); }
  fn d(a: M): void { PrintLn(a as f64); }
  static fn s(a: int64): void { PrintLn(a); }
};
type H = class { k: K; };
fn mk(): K { return new K(1); }'
M='Argument: int64 erwartet, pchar gegeben'
pruefe() { # name, rumpf, meldung ("" = gueltig), ausgabe
  printf '%s\n%s\nfn main(): int64 { var s: pchar := "x"c; var w: Kg := 2; var k: K := new K(1);\n var h: H := new H(); h.k := k; var v := new K(1); var a: K[2]; a[0] := k;\n%s\n return 0; }\n' "$H" "${5:-}" "$2" > "$TMP/g.lyx"
  rm -f "$TMP/g"
  "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -o "$TMP/g" > "$TMP/l" 2>&1; local rc=$?
  if [ -n "$3" ]; then
    if [ $rc != 0 ] && grep -qF "$3" "$TMP/l" && [ ! -e "$TMP/g" ]; then echo "PASS weist ab: $1"
    else echo "FAIL $1 rc $rc: $(head -3 "$TMP/l")"; FAIL=$((FAIL+1)); fi
  else
    local o; o="$(echo $( (ulimit -v 4000000; timeout 20 "$TMP/g") 2>&1))"
    if [ "$o" = "$4" ]; then echo "PASS $1"; else echo "FAIL $1 -- [$o] $(grep -i error "$TMP/l" | head -2)"; FAIL=$((FAIL+1)); fi
  fi
}
pruefe "Variable" 'k.m(s);' "$M"
pruefe "var ohne Typ" 'v.m(s);' "$M"
pruefe "Feld" 'h.k.m(s);' "$M"
pruefe "Aufrufergebnis" 'mk().m(s);' "$M"
pruefe "Element" 'a[0].m(s);' "$M"
pruefe "new direkt" 'new K(1).m(s);' "$M"
pruefe "Klassenmethode" 'K.s(s);' "$M"
pruefe "Konstruktor" 'var c: K := new K(s);' "$M"
pruefe "geerbt" 'k.b(s);' "$M"
pruefe "geerbt ueber Feld" 'h.k.b(s);' "$M"
pruefe "benannt" 'k.m(a: s);' "$M"
pruefe "Dimension Methode" 'k.d(w);' "Dimensionsgrenzen"
pruefe "Dimension freie Funktion" 'd(w);' "Dimensionsgrenzen" "" 'fn d(a: M): void { }'
pruefe "Parameter als Empfaenger" 'p(k, s);' "$M" "" 'fn p(k: K, s: pchar): void { k.m(s); }'
pruefe "self/super" '' "$M" "" 'type Z = class extends Basis { fn a(s: pchar): void { super.b(s); } };'
pruefe "self" '' "$M" "" 'type Z = class { fn m(a: int64): void {} fn a(s: pchar): void { self.m(s); } };'
pruefe "gueltig" 'k.m(5); v.m(6); a[0].b(7); K.s(8); k.d(3); var x: M := 4; h.k.d(x); d(x);' "" "5 6 7 8 3.000000 4.000000 4" 'fn d(a: M): void { PrintLn(a as int64); }'
[ $FAIL = 0 ] && echo "ALL PASS" || { echo "$FAIL FAIL"; exit 1; }
