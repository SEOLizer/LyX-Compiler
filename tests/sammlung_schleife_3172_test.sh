#!/usr/bin/env bash
# tests/sammlung_schleife_3172_test.sh — #3172/#2831: `for x in S`,
# Laufzeit der Map-Schleife und von `delete`: std.mapops (#3172, #2831), vom Parser importiert.
# `for k, v in m`, `delete m[k]` auf x86-64, arm64 und riscv64.
#
# Gemessen wird gegen die Indexschleife und ein Referenzfeld, nicht gegen eine
# Zahl im Kopf; besuchte Elemente werden in Reihenfolge protokolliert.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

# Folge der Besuche: Sammlung gegen Indexschleife; leer, ein Element, continue,
# break, Schachtelung, array[T] als Parameter, Wertkopie, alte Formen.
cat > "$TMP/a.lyx" <<'LYX'
type P = struct { x: int64; };
fn par(p: array[int64]) { for x in p { PrintLn(IntToStr(x)); } }
fn main(): int64 {
  var fest: [3]int64 := [1, 2, 3];
  var d: array[int64];
  var n: int64 := 0;
  for x in d { n++; }
  PrintLn(IntToStr(n));
  push(d, 9);
  for x in d { n++; }
  PrintLn(IntToStr(n));
  for x in fest { PrintLn(IntToStr(x)); }
  for i in 0..len(fest)-1 { PrintLn(IntToStr(fest[i])); }
  for x in fest do { if (x == 1) { continue; } for y in fest { PrintLn(IntToStr(x * 10 + y)); } if (x == 2) { break; } }
  var s: array<pchar>;
  push(s, "eins"c); push(s, "zwei"c);
  for t in s { PrintLn(t); }
  push(d, 7);
  par(d);
  var ps: P[2]; ps[0].x := 3; ps[1].x := 4;
  for p in ps { PrintLn(IntToStr(p.x)); p.x := 100; }
  PrintLn(IntToStr(ps[0].x + ps[1].x));
  for i in 0..2 { n++; }
  for i in range(2) { n++; }
  for i := 1 to 2 { n++; }
  for i := 2 downto 1 { n++; }
  PrintLn(IntToStr(n));
  return 0;
}
LYX
printf '%s\n' 0 1 1 2 3 1 2 3 21 22 23 eins zwei 9 7 3 4 7 10 > "$TMP/a.soll"

# Map: Zufallsfolge aus Einfuegen/Loeschen gegen ein Referenzfeld (Schluessel
# mit Schritt 8 bilden Sondierketten), dazu pchar-Schluessel und leere Map.
cat > "$TMP/m.lyx" <<'LYX'
var glob: Map<int64,int64> := {7:70};
fn main(): int64 {
  var e: Map<int64,int64>;
  for k, v in e { PrintLn("NIE"c); }
  delete e[1];
  PrintLn(IntToStr(len(e)));
  var one: Map<int64,int64> := {0:0};
  var c: int64 := 0;
  for k, v in one { c++; }
  PrintLn(IntToStr(c));
  delete one[0];
  one[0] := 5;
  PrintLn(IntToStr(one[0] * 10 + len(one)));
  var m: Map<int64,int64>;
  var ref: int64[64];
  var seed: int64 := 12345;
  var fehler: int64 := 0;
  for r in range(20000) {
    seed := (seed * 1103515245 + 12345) % 2147483648;
    var k: int64 := (seed >> 8) % 64;
    if ((seed >> 20) % 3 == 0) { delete m[k * 8]; ref[k] := 0; }
    else { m[k * 8] := r + 1; ref[k] := r + 1; }
    if (r % 97 == 0) {
      var anz: int64 := 0;
      for i in range(64) {
        if (ref[i] != 0) { anz++; if (m[i * 8] != ref[i]) { fehler++; } }
        else { if ((i * 8) in m) { fehler++; } }
      }
      var gesehen: int64 := 0;
      for q, w in m { gesehen++; if (ref[q / 8] != w) { fehler++; } }
      if (gesehen != anz || len(m) != anz) { fehler++; }
    }
  }
  PrintLn(IntToStr(fehler));
  var u: Map<int64,int64> := {1:10, 2:20, 3:30};
  for k, v in u { m[k] := 0; }
  for k, v in u { u[k] += 1; if (k == 2) { break; } }
  PrintLn(IntToStr(u[1] + u[2] + u[3]));
  for k, v in glob { PrintLn(IntToStr(k + v)); }
  var sm: Map<pchar,int64> := {"a"c:1, "bä"c:2, "cc"c:3};
  delete sm["bä"c]; delete sm["zz"c];
  for k, v in sm { PrintLn(k); PrintLn(IntToStr(v)); }
  PrintLn(IntToStr(len(sm) * 100 + sm["cc"c] * 10 + sm["a"c]));
  var delete: [2]int64 := [0, 0];
  delete[0] := 4;
  PrintLn(IntToStr(delete[0]));
  return 0;
}
LYX
# m[k] := 0 im ersten u-Durchlauf schreibt in eine ANDERE Map: waere verboten,
# waere m die durchlaufene.
printf '%s\n' 0 1 51 0 62 77 cc 3 a 1 231 4 > "$TMP/m.soll"

for t in x86_64 arm64 riscv64; do
  f=""; q=""
  [ $t = arm64 ] && { f="--target=arm64"; q="$QEMU_ARM64"; }
  [ $t = riscv64 ] && { f="--target=riscv64"; q="$QEMU_RISCV64"; }
  for p in a m; do
    rm -f "$TMP/$p"
    if ! "$LYXC" "$TMP/$p.lyx" --std-path="$ROOT" $f -o "$TMP/$p" > "$TMP/$p.cl" 2>&1; then
      no "$p $t" "uebersetzt nicht: $(grep -m1 -i error "$TMP/$p.cl")"; continue
    fi
    timeout 120 $q "$TMP/$p" > "$TMP/$p.ist" 2>&1
    if cmp -s "$TMP/$p.ist" "$TMP/$p.soll"; then ok "$p $t"; else no "$p $t" "$(tr '\n' ' ' < "$TMP/$p.ist")"; fi
  done
done

# Abweisungen: Meldung UND keine Ausgabedatei.
ab() {  # name, anweisung, meldungsteil
  printf '%s\n' "fn main(): int64 {" "var a: array<int64>; var m: Map<int64,int64>; var i: int64 := 0;" "$2" "return 0; }" > "$TMP/e.lyx"
  rm -f "$TMP/e"
  "$LYXC" "$TMP/e.lyx" --std-path="$ROOT" -o "$TMP/e" > "$TMP/e.cl" 2>&1
  if [ ! -e "$TMP/e" ] && grep -q -- "$3" "$TMP/e.cl"; then ok "$1"; else no "$1" "$(grep -m1 -i error "$TMP/e.cl")"; fi
}
ab "gleiche Namen"     'for k, k in m { }'                       "verschiedene Namen"
ab "k,v auf Array"     'for i, s in a { }'                       "vom Typ Map"
ab "x in Map"          'for x in m { }'                          "T\[N\] oder array<T>"
ab "x in int64"        'for x in i { }'                          "T\[N\] oder array<T>"
ab "Name ausser Sicht" 'if (i == 1) { var z: array<int64>; } for x in z { }' "T\[N\] oder array<T>"
ab "delete auf Array"  'delete a[0];'                            "vom Typ Map"
ab "Schluesseltyp"     'delete m["x"c];'                         "pchar gegeben"
ab "push im Rumpf"     'for x in a { push(a, 1); }'              "push/pop"
ab "delete im Rumpf"   'for k, v in m { delete m[k]; }'          "delete auf die durchlaufene Map"
ab "Einfuegen"         'for k, v in m { m[k+1] := 2; }'          "Schleifenschluessel"
ab "k geaendert"       'for k, v in m { k := 5; m[k] := 1; }'    "Zuweisung an k"
ab "Map neu"           'for k, v in m { m := {1:1}; }'           "neu zugewiesen"

# @wcet: feste Groesse ist nachweisbar, Map und array<T> werden gemeldet.
printf '@wcet(2000)\nfn g(): int64 { var a: int64[3]; var s: int64 := 0; for x in a { s := s + x; } return s; }\nfn main(): int64 { return g(); }\n' > "$TMP/w.lyx"
if "$LYXC" "$TMP/w.lyx" --std-path="$ROOT" -o "$TMP/w" > "$TMP/w.cl" 2>&1; then ok "wcet festes Array"; else no "wcet festes Array" "$(grep -m1 -i error "$TMP/w.cl")"; fi
printf '@wcet(2000)\nfn g() { var m: Map<int64,int64>; for k, v in m { } }\nfn main(): int64 { g(); return 0; }\n' > "$TMP/w.lyx"
if ! "$LYXC" "$TMP/w.lyx" --std-path="$ROOT" -o "$TMP/w" > "$TMP/w.cl" 2>&1 && grep -q "nicht nachweisbar" "$TMP/w.cl"; then ok "wcet Map gemeldet"; else no "wcet Map gemeldet" "$(grep -m1 -i error "$TMP/w.cl")"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
