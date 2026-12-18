#!/usr/bin/env bash
# tests/null_sicherheit_2830_test.sh -- #2830: T/T?-Pruefung, Verengung, `x!`.
#
# Beide Seiten: was gemeldet werden MUSS (Meldung mit #2830, kein Erzeugnis)
# und was NICHT gemeldet werden darf (uebersetzt, laeuft, liefert die Ausgabe).
# Laufzeit: x86-64, dazu arm64/riscv64 unter qemu; lyxos/wasm32 nur Erzeugnis.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

KOPF='unit main;
type P = class {
  v: int64; s: pchar; f: f64; next: P?; arr: int64[];
  fn get(): int64 { return self.v; }
  virtual fn virt(): int64 { return self.v + 1; }
  fn weiter(): P? { return self.next; }
  fn nimm(o: P) { self.v := o.v; }
};
fn mk(x: int64): P? {
  if (x == 0) { return null; }
  var p: P := new P();
  p.v := x; p.s := "hallo"; p.arr := [7, 8, 9];
  return p;
}
fn nimm(p: P): int64 { return p.v; }
fn str(): pchar? { return "abc"; }
fn zahlen(): int64[]? { var a: int64[] := [1, 2, 3]; return a; }'

# abgewiesen: name, Rumpf von main (oder zusaetzliche Deklarationen), Muster
ab() {
  printf '%s\n%s\nfn main(): int64 {\n%s\n  return 0;\n}\n' "$KOPF" "$2" "$3" > "$TMP/a.lyx"; rm -f "$TMP/a"
  "$LYXC" "$TMP/a.lyx" --std-path="$ROOT" -o "$TMP/a" >"$TMP/a.log" 2>&1
  if [ $? -ne 0 ] && [ ! -e "$TMP/a" ] && grep -q '#2830' "$TMP/a.log"; then ok
  else nok "nicht abgewiesen: $1 -- $(grep -m1 error "$TMP/a.log")"; fi
}
P='  var p: P? := mk(1);'

ab "null an T (Deklaration)"      ''  '  var a: P := null;'
ab "null an int64"                ''  '  var a: int64 := null;'
ab "T? an T (Deklaration)"        ''  '  var a: P := mk(1);'
ab "T? an T (Zuweisung)"          ''  "$P  var a: P := new P(); a := p;"
ab "T? an Feld T"                 ''  '  var a: P := new P(); a.s := str();'
ab "T? als Rueckgabe T"           'fn g(): P { return mk(0); }' ''
ab "return null bei T"            'fn g(): pchar { return null; }' ''
ab "null auf Modulebene"          'var g: P := null;' ''
ab "Default null an T"            'fn g(a: pchar = null) { }' ''
ab "T? als Argument"              ''  "$P  nimm(p);"
ab "null als Argument"            ''  '  nimm(null);'
ab "T? als Methodenargument"      ''  "$P  var a: P := new P(); a.nimm(p);"
ab "Feldzugriff"                  ''  "$P  PrintLn(p.v);"
ab "Feldschreiben"                ''  "$P  p.v := 2;"
ab "Methodenaufruf"               ''  "$P  PrintLn(p.get());"
ab "Index auf T?"                 ''  '  var a: int64[]? := zahlen(); PrintLn(a[0]);'
ab "pchar?-Index"                 ''  '  var s: pchar? := str(); PrintLn(s[0] as int64);'
ab "Zugriff auf Aufrufergebnis"   ''  '  PrintLn(mk(1).v);'
ab "Kette ueber T?-Feld"          ''  '  var a: P := new P(); PrintLn(a.next.v);'
ab "?. auf Referenzfeld ist T?"   ''  "$P  var a: P := p?.next;"
ab "?? mit null-Ersatz"           ''  "$P  var a: P := p ?? null;"
ab "Ersatz mit T? verengt nicht"  ''  '  var z: P? := mk(0); if (z == null) { z := mk(9); } PrintLn(z.v);'
ab "Zuweisung hebt Verengung auf" ''  "$P  if (p != null) { p := mk(0); PrintLn(p.v); }"
ab "Verengung endet mit dem Zweig" '' "$P  if (p != null) { } PrintLn(p.v);"
ab "else-Zweig nicht verengt"     ''  "$P  if (p != null) { } else { PrintLn(p.v); }"
ab "Schleife mit Ruecksprung"     ''  "$P  var i: int64 := 0; if (p == null) { return 1; } while (i < 2) { PrintLn(p.v); p := mk(0); i := i + 1; }"
ab "|| verengt nicht im then"     ''  "$P  if (p != null || 1 == 1) { PrintLn(p.v); }"
ab "Feldzuweisung hebt Feld auf"  ''  '  var a: P := new P(); var b: P := a; if (a.next != null) { b.next := null; PrintLn(a.next.v); }'
ab "int64? ist unzulaessig"       ''  '  var x: int64? := 0;'
ab "bool? als Parameter"          'fn g(b: bool?) { }' ''
ab "Enum? unzulaessig"            'enum F { R, G };
fn g(x: F?) { }' ''

# KP-4: `?.` / `?[` auf Referenzen liefern T? auch ohne `?` am Feld.
ab "?. auf pchar-Feld in pchar"   ''  "$P  var s: pchar := p?.s;"
ab "?[ auf Referenz-Elemente"     ''  '  var a: pchar[] := ["a"]; var s: pchar := a?[9];'
ab "Wert-Struct?"                 'type S = struct { a: int64; };
fn g(x: S?) { }' ''
ab "nullbarer Funktionswert"      'type Cb = fn(): int64;' '  var f: Cb? := null; PrintLn(f());'

# angenommen + Wirkung: name, Deklarationen, Rumpf, Ausgabe, Ausgangswert
an() {
  printf 'import std.io;\n%s\n%s\nfn main(): int64 {\n%s\n  return 0;\n}\n' "$KOPF" "$2" "$3" \
    | sed 's/^unit main;$//' > "$TMP/c.lyx"
  local t cmd got rc
  for t in x86 arm64 riscv; do
    rm -f "$TMP/c"
    if [ $t = x86 ]; then cmd=""; else
      cmd=${QEMU_ARM64:-fehlt}; [ $t = riscv ] && cmd=${QEMU_RISCV64:-fehlt}
      command -v $cmd >/dev/null 2>&1 || { echo "SKIP $t: $cmd fehlt"; continue; }
    fi
    if ! "$LYXC" "$TMP/c.lyx" --std-path="$ROOT" $OPT $([ $t != x86 ] && echo --target=$t) -o "$TMP/c" >"$TMP/c.log" 2>&1; then
      nok "$1 [$t]: uebersetzt nicht -- $(grep -m1 -i error "$TMP/c.log")"; continue
    fi
    got="$(timeout 20 $cmd "$TMP/c" 2>&1)"; rc=$?
    got="$(printf '%s' "$got" | tr '\n' ' ')"
    if [ "$got" = "$4" ] && [ "$rc" = "$5" ]; then ok; else nok "$1 [$t]: '$got' rc=$rc, erwartet '$4' rc=$5"; fi
  done
}

an "x! an allen Stellen" '' '
  var p: P? := mk(5);
  PrintLn(p!.v); PrintLn(p!.get()); PrintLn(p!.virt()); PrintLn(p!.arr[1]);
  PrintLn(nimm(p!));
  p!.v := 11;
  var q: P := p!; PrintLn(q.v);
  p!.next := mk(3); PrintLn(p!.next!.v); PrintLn(p!.weiter()!.v);
  var s: pchar := str()!; PrintLn(s); PrintLn(s[1] as int64); PrintLn(str()![2] as int64);
  var a: int64[]? := zahlen();
  a![0] := 40; PrintLn(a![0] + a![1]); PrintLn(a!.length); PrintLn(len(a!));' \
  "5 5 6 8 5 11 3 3 abc 98 99 42 3 3" 0

an "Verengung" '' '
  var p: P? := mk(5);
  if (p != null) { PrintLn(p.v); }
  if (null != p && p.v > 0) { PrintLn(p.get()); }
  var z: P? := mk(0);
  if (z == null || z.v == 0) { PrintLn("leer"); }
  var c: P? := p; var n: int64 := 0;
  while (c != null) { n := n + c.v; c := c.next; }
  PrintLn(n);
  var h: P := new P(); h.next := mk(4);
  if (h.next != null) { PrintLn(h.next.v); }
  if (z == null) { z := new P(); z.v := 9; }
  PrintLn(z.v);
  var y: P? := mk(2);
  if (y == null) { return 1; }
  PrintLn(y.v + nimm(y));' \
  "5 5 leer 5 4 9 4" 0

an "?. auf Wertfeld, ?[ mit Ersatz, Praefix-!, != ohne Abstand" '' '
  var p: P? := mk(2);
  var n: int64 := p?.v; PrintLn(n);
  var q: int64[] := [1]; var w: int64 := q?[9] ?? -1; PrintLn(w);
  var b: bool := false;
  if (!b) { PrintLn("nicht"); }
  if (!(p!.v == 3)) { PrintLn("praefix"); }
  if (p!=null) { PrintLn(p.v); }' \
  "2 -1 nicht praefix 2" 0

an "a!.push schreibt in a zurueck" 'fn neu(): int64[]? { var a: int64[] := []; return a; }' '
  var a: int64[]? := neu(); var i: int64 := 0;
  while (i < 100) { a!.push(i); i := i + 1; }
  while (i < 200) { push(a!, i); i := i + 1; }
  PrintLn(len(a!)); PrintLn(a![199]); var y: int64 := pop(a!); PrintLn(y); PrintLn(a!.length);' \
  "200 199 199 199" 0

an "nullbarer Funktionswert nach Verengung" 'type Cb = fn(): int64;
fn eins(): int64 { return 1; }' '
  var f: Cb? := eins; if (f != null) { PrintLn(f()); }' \
  "1" 0

an "?? und ?. bleiben" '' '
  var z: P? := mk(0);
  var f: P := z ?? new P(); PrintLn(f.v);
  PrintLn(z?.v);
  var s: pchar := str() ?? "x"; PrintLn(s);' \
  "0 0 abc" 0

an "x! auf null: Klasse" '' '
  PrintLn("vor"); var p: P? := mk(0); var q: P := p!; PrintLn("nach");' \
  "vor null assertion failed" 1
an "x! auf null: Feld" '' '
  PrintLn("vor"); var p: P? := mk(0); PrintLn(p!.v);' \
  "vor null assertion failed" 1
an "x! auf null: pchar" 'fn leer(): pchar? { return null; }' '
  PrintLn("vor"); PrintLn(leer()!);' \
  "vor null assertion failed" 1
# -O2: das Ergebnis ist unbenutzt -- die Pruefung darf nicht wegfallen.
OPT=-O2
an "x! auf null unter -O2, Ergebnis unbenutzt" '' '
  PrintLn("vor"); var p: P? := mk(0); var q: P := p!; PrintLn("nach");' \
  "vor null assertion failed" 1
OPT=
an "null as T bleibt der ausdrueckliche Weg" '' '
  var a: P := null as P; PrintLn("ok");' \
  "ok" 0

# lyxos/wasm32 laufen hier nicht: das Erzeugnis muss entstehen und die Meldung tragen.
printf '%s\nfn main(): int64 { var p: P? := mk(0); return p!.v; }\n' "$KOPF" > "$TMP/o.lyx"
if "$LYXC" "$TMP/o.lyx" --std-path="$ROOT" --target=lyxos -o "$TMP/o" >"$TMP/o.log" 2>&1 \
   && grep -q "null assertion failed" "$TMP/o" \
   && sed 's/p!\.v/p?.v/' "$TMP/o.lyx" > "$TMP/o2.lyx" \
   && "$LYXC" "$TMP/o2.lyx" --std-path="$ROOT" --target=lyxos -o "$TMP/o2" >>"$TMP/o.log" 2>&1 \
   && ! grep -q "null assertion failed" "$TMP/o2"; then ok
else nok "lyxos: $(grep -m1 -i error "$TMP/o.log")"; fi

# Grenze importierter Units: Signaturen tragen die Angaben.
mkdir -p "$TMP/u"
cat > "$TMP/u/nlib.lyx" <<'LIB'
unit nlib;
pub fn such(): pchar? { return null; }
pub fn braucht(s: pchar) { }
LIB
printf 'import nlib;\nfn main(): int64 { var s: pchar := such(); return 0; }\n' > "$TMP/u/m1.lyx"
printf 'import nlib;\nfn main(): int64 { braucht(null); return 0; }\n' > "$TMP/u/m2.lyx"
printf 'import nlib;\nfn main(): int64 { var s: pchar := such() ?? "a"; braucht(s); return 0; }\n' > "$TMP/u/m3.lyx"
for m in m1 m2; do
  if ! "$LYXC" "$TMP/u/$m.lyx" -I "$TMP/u" --std-path="$ROOT" -o "$TMP/u/$m" >"$TMP/u/$m.log" 2>&1 \
     && grep -q '#2830' "$TMP/u/$m.log"; then ok; else nok "Import $m nicht abgewiesen: $(grep -m1 error "$TMP/u/$m.log")"; fi
done
if "$LYXC" "$TMP/u/m3.lyx" -I "$TMP/u" --std-path="$ROOT" -o "$TMP/u/m3" >"$TMP/u/m3.log" 2>&1; then ok
else nok "Import m3 faelschlich abgewiesen: $(grep -m1 error "$TMP/u/m3.log")"; fi

# @wcet: `x!` kostet keine Schleife, die Schranke bleibt nachweisbar.
printf '%s\n@wcet(100)\nfn w(p: P?): int64 { return p!.v; }\nfn main(): int64 { return w(mk(1)); }\n' "$KOPF" > "$TMP/w.lyx"
if "$LYXC" "$TMP/w.lyx" --std-path="$ROOT" -o "$TMP/w" >"$TMP/w.log" 2>&1; then "$TMP/w"; [ $? = 1 ] && ok || nok "@wcet Lauf"
else nok "@wcet: $(grep -m1 -i error "$TMP/w.log")"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
