#!/usr/bin/env bash
# tests/klasse_wert_3475_test.sh -- #3475-Nachzug: die as-Pruefung darf an
# methodenlosen Klassen einer Kette nichts aendern, was vorher ging (Wert ohne
# `new`, Referenz-Zuweisung, new, [N]T). Die Werte sind am Stand von develop vor
# #3475 gemessen; zweite Haelfte: jede Anlagestelle traegt die Kennung (richtiger
# Downcast geht), ein Fehlcast scheitert laut.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null

kette() { printf 'type Base = class { a: int64; };\ntype Derived = class extends Base { b: int64; };\nfn P(v: int64) { PrintLn(v); }\n'; }
# fall <name> <ziele> <rc> <ausgabe> <kopf> <rumpf>
fall() {
  local n=$1 ziele=$2 rc=$3 soll=$4 t q o r
  { kette; printf '%s\nfn main(): int64 { %s return 0; }\n' "$5" "$6"; } > "$T/$n.lyx"
  for t in $ziele; do
    if ! "$LYXC" --std-path=. --target=$t "$T/$n.lyx" -o "$T/bin" > "$T/log" 2>&1; then
      nok "$n $t" "$(grep -m1 -i error "$T/log")"; continue
    fi
    q=""; [ $t = arm64 ] && q="${QEMU_ARM64:-}"; [ $t = riscv64 ] && q="${QEMU_RISCV64:-}"
    if [ $t != x86_64 ] && [ -z "$q" ]; then echo "HINWEIS: kein qemu fuer $t"; continue; fi
    o=$(timeout 10 $q "$T/bin" 2>&1); r=$?
    o=$(echo $o)
    [ "$r" = "$rc" ] && [ "$o" = "$soll" ] && ok "$n $t" || nok "$n $t" "rc=$r '$o', erwartet rc=$rc '$soll'"
  done
}
X=x86_64; ALLE="x86_64 arm64 riscv64"

# Bestand (develop): Wert ohne new gibt es nur auf x86
fall var     $X 0 "42" "" 'var d: Derived; d.a := 40; d.b := 2; P(d.a + d.b);'
fall varbase $X 0 "40" "" 'var d: Base; d.a := 40; P(d.a);'
fall kopie   $X 0 "9 9 2" "" 'var d: Derived; d.a := 1; d.b := 2; var e: Derived := d; e.a := 9; P(d.a); P(e.a); P(e.b);'
fall zuw     $X 0 "9 9" "" 'var d: Derived; d.a := 1; var e: Derived; e := d; e.a := 9; P(d.a); P(e.a);'
fall param   $X 0 "99" 'fn f(d: Derived) { d.a := 99; }' 'var d: Derived; d.a := 1; f(d); P(d.a);'
fall pbase   $X 0 "99 6" 'fn f(d: Base) { d.a := 99; }' 'var d: Derived; d.a := 1; d.b := 6; f(d); P(d.a); P(d.b);'
fall upvar   $X 0 "3" "" 'var d: Derived; d.a := 3; var b: Base := d; P(b.a);'
fall is_ohne_as $X 0 "0" "" 'var d: Derived; var b: Base := d; P((b is Derived) as int64);'
# gewollt anders als develop: mit `as` traegt das Objekt die Kennung, `is` sieht den Wert
fall is_mit_as  $X 0 "1" "" 'var d: Derived; var b: Base := d as Base; P((b is Derived) as int64);'
fall new   "$ALLE" 0 "9 2" "" 'var d: Derived := new Derived(); d.a := 1; d.b := 2; var e: Derived := d; e.a := 9; P(d.a); P(d.b);'
fall arr   "$ALLE" 0 "1 2 7" "" 'var x: [3]Derived; x[0].a := 1; x[1].a := 2; x[1].b := 7; P(x[0].a); P(x[1].a); P(x[1].b);'

# Richtiger Downcast: jede Anlagestelle schreibt die Kennung
AS='var e: Derived := b as Derived; P(e.b);'
fall dc_var    $X 0 "5" "" "var d: Derived; d.b := 5; var b: Base := d as Base; $AS"
fall dc_new    "$ALLE" 0 "6" "" "var d: Derived := new Derived(); d.b := 6; var b: Base := d as Base; $AS"
fall dc_arr    "$ALLE" 0 "3" "" "var x: [2]Derived; x[1].b := 3; var b: Base := x[1]; $AS"
fall dc_arr2   $X 0 "3" "" "var x: [2][2]Derived; x[1][1].b := 3; var b: Base := x[1][1]; $AS"
fall dc_global $X 0 "3" 'var gx: [2]Derived;' "gx[1].b := 3; var b: Base := gx[1]; $AS"
fall dc_feld   $X 0 "3" 'type H = class { x: [2]Derived; };' "var h := new H(); h.x[1].b := 3; var b: Base := h.x[1]; $AS"
fall dc_sfeld  $X 0 "3" 'type S = struct { x: [2]Derived; };' "var h: S; h.x[1].b := 3; var b: Base := h.x[1]; $AS"
fall dc_newarr $X 0 "3" "" "var x := new Derived[2]; x[1].b := 3; var b: Base := x[1]; $AS"

# Fehlcast auf ein echtes Base-Objekt: laut, nie stilles Ueberschreiben
NEIN='var d: Derived := b as Derived; d.b := 1; P(9);'
fall nein_var    $X 1 "invalid cast" "" "var b: Base; $NEIN"
fall nein_new    "$ALLE" 1 "invalid cast" "" "var b: Base := new Base(); $NEIN"
fall nein_arr    "$ALLE" 1 "invalid cast" "" "var x: [2]Base; var b: Base := x[1]; $NEIN"
fall nein_global $X 1 "invalid cast" 'var g: [2]Base;' "var b: Base := g[1]; $NEIN"
fall nein_newarr $X 1 "invalid cast" "" "var x := new Base[2]; var b: Base := x[1]; $NEIN"

echo "== klasse_wert_3475: $PASS PASS, $FAIL FAIL =="
[ $FAIL -eq 0 ]
