#!/usr/bin/env bash
# tests/ansicht_3169_test.sh -- #3169: Teilbereiche ohne Kopie, `a[lo..hi]`
# als Ansicht<T> (std.ansicht), auf x86-64, arm64 und riscv64.
#
# Beide Seiten: gueltige Zugriffe wirken beim Aufrufer, ungueltige brechen
# unter --runtime-checks mit "index out of bounds" (rc 1) ab bzw. werden beim
# Uebersetzen abgewiesen. "Ohne Kopie": dasselbe Programm braucht fuer 8 und
# 8192 Elemente gleich lang.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null

ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

ZIELE="linux"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64" || echo "HINWEIS: kein qemu-aarch64"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv64" || echo "HINWEIS: kein qemu-riscv64"

# bau <datei> <ziel> [flags] -> $TMP/p.bin, Protokoll in $TMP/c.log
bau() {
  rm -f "$TMP/p.bin"
  local t="$2"; [ "$t" = linux ] && t=""
  ( cd "$TMP" && "$LYXC" "$1" --std-path="$ROOT" ${t:+--target=$t} $3 -o "$TMP/p.bin" ) >"$TMP/c.log" 2>&1
  [ -f "$TMP/p.bin" ]
}
lauf() { # <ziel> [argumente]
  local z="$1"; shift
  case "$z" in
    linux) timeout 20 "$TMP/p.bin" "$@" ;;
    arm64) timeout 40 "$QEMU_ARM64" "$TMP/p.bin" "$@" ;;
    riscv64) timeout 40 "$QEMU_RISCV64" "$TMP/p.bin" "$@" ;;
  esac
}

cat > "$TMP/werk.lyx" <<'E'
unit werk;
import std.ansicht;
pub fn summe(d: Ansicht<int64>): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < len(d)) { s := s + d[i]; i := i + 1; }
  return s;
}
pub fn lokal(): int64 {
  var a: int64[8]; a[3] := 4; a[4] := 5;
  var t: Ansicht<int64> := a[3..4];
  t[0] := t[0] + 1;
  return a[3] * 10 + summe(t);
}
E

# --- Wirkung am Wert ----------------------------------------------------------
cat > "$TMP/wert.lyx" <<'E'
unit main;
import std.ansicht;
import werk;
type R = int64 range 0..100;
type K = class { x: int64; pub fn m(d: Ansicht<int64>): int64 { var u: Ansicht<int64> := d; return u[1] + self.x; } };
fn lies(d: Ansicht<int64>): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < len(d)) { s := s * 10 + d[i]; i := i + 1; }
  return s;
}
fn schreib(d: Ansicht<int64>) { d[0] := 7; d[6] := 9; }
fn durch(d: Ansicht<int64>): Ansicht<int64> { return d; }
fn ausParam(d: int64[]): Ansicht<int64> { return d[1..2]; }
fn main(): int64 {
  var data: [16]int64;
  var i: int64 := 0; while (i < 16) { data[i] := i % 10; i := i + 1; }
  var teil: Ansicht<int64> := data[2..8];
  if (len(teil) != 7) { return 1; }
  if (lies(teil) != 2345678) { return 2; }
  if (lies(data[2..2]) != 2) { return 3; }
  schreib(data[2..8]);
  if (data[2] != 7) { return 4; }
  if (data[8] != 9) { return 5; }
  teil[1] := 42;
  if (data[3] != 42) { return 6; }
  var t2: Ansicht<int64> := durch(teil);
  if (t2[1] != 42) { return 7; }
  var f: [4]f64; f[1] := 1.5; f[2] := 2.25;
  var tf: Ansicht<f64> := f[1..2];
  var x: f64 := tf[0] + tf[1];
  if (x != 3.75) { return 8; }
  tf[0] := 2.0;
  if (f[1] != 2.0) { return 9; }
  var dy: int64[] := [1,2,3,4];
  var td: Ansicht<int64> := ausParam(dy);
  if (lies(td) != 23) { return 10; }
  var b: [4]int8; b[2] := 0 - 3;
  var tb: Ansicht<int8> := b[2..3];
  tb[1] := 200;
  if (tb[0] != 0 - 3) { return 11; }
  if (b[3] != 0 - 56) { return 12; }
  if (summe(data[9..11]) != 1 + 0 + 9) { return 13; }
  if (lokal() != 60) { return 14; }
  var k: K := new K(); k.x := 100;
  if (k.m(dy[0..1]) != 102) { return 15; }
  var bo: bool[2]; bo[1] := true;
  var tbo: Ansicht<bool> := bo[0..1];
  if (!tbo[1]) { return 16; }
  if (teil.laenge != 7) { return 20; }
  if (peek64(teil.daten) != 7) { return 21; }
  var t3: Ansicht<int64> := teil; var y := t3[1];
  if (y != 42) { return 22; }
  // Gegenprobe: die uebrigen `..`-Bedeutungen bleiben.
  var r: R := 100; var c: int64 := 0;
  match r { case 0..9 => { c := 1; } case 10..100 => { c := 2; } }
  if (c != 2) { return 17; }
  var ob: int64 := 3; var n: int64 := 0; for j in 0..ob { n := n + j; }
  if (n != 6) { return 18; }
  if (!(n in 2..9)) { return 19; }
  return 0;
}
E
for z in $ZIELE; do
  for fl in "" --runtime-checks; do
    if bau wert.lyx "$z" "$fl"; then
      lauf "$z" >/dev/null 2>&1; rc=$?
      [ "$rc" = 0 ] && ok "Wirkung am Wert ($z $fl)" || bad "Wirkung am Wert ($z $fl): Pruefung $rc"
    else bad "Wirkung am Wert ($z $fl) uebersetzt nicht: $(grep -m2 -i error "$TMP/c.log")"; fi
  done
done

cat > "$TMP/glob.lyx" <<'E'
unit main;
import std.ansicht;
var gf: [8]int64;
var gd: int64[] := [1,2,3,4,5,6,7,8];
fn schreib(t: Ansicht<int64>) { t[0] := 70; }
fn main(): int64 {
  gf[2] := 5;
  var a: Ansicht<int64> := gf[2..4];
  if (a[0] != 5) { return 2; }
  schreib(a); if (gf[2] != 70) { return 3; }
  var b: Ansicht<int64> := gd[1..2];
  if (b[1] != 3) { return 4; }
  schreib(gd[3..4]); if (gd[3] != 70) { return 5; }
  if (len(b) != 2) { return 6; }
  return 0;
}
E
for z in $ZIELE; do
  for fl in "" --runtime-checks; do
    if bau glob.lyx "$z" "$fl"; then
      lauf "$z" >/dev/null 2>&1; rc=$?
      [ "$rc" = 0 ] && ok "Modulvariable als Basis ($z $fl)" || bad "Modulvariable als Basis ($z $fl): Pruefung $rc"
    else bad "Modulvariable als Basis ($z $fl) uebersetzt nicht: $(grep -m2 -i error "$TMP/c.log")"; fi
  done
done

# #3526: Typ wird ergaenzt; push VOR der Ansicht und pop danach bleiben erlaubt.
cat > "$TMP/ohne.lyx" <<'E'
unit main;
import std.ansicht;
fn s(d: Ansicht<int64>): int64 { return d[0] + d[1]; }
fn p(a: int64[]): int64 { var t := a[1..2]; return s(t); }
fn main(): int64 {
  var data: [8]int64; data[2] := 3; data[3] := 4;
  var teil := data[2..4]; if (len(teil) != 3) { return 1; } if (s(teil) != 7) { return 2; }
  teil[0] := 9; if (data[2] != 9) { return 3; }
  let l := data[3..3]; if (l[0] != 4) { return 4; }
  var f: f64[] := [1.5, 2.5]; var tf := f[0..1]; if (tf[0] + tf[1] != 4.0) { return 5; }
  var d: int64[] := [0, 5, 6]; if (p(d) != 11) { return 6; }
  d.push(1); var u := d[0..3]; d.pop(); if (u[1] != 5) { return 7; }
  return 0;
}
E
# #3526: @bounds_check(true) prueft die Ansicht auch ohne --runtime-checks.
printf 'unit main;\nimport std.ansicht;\n@bounds_check(true)\nfn lies(d: Ansicht<int64>, i: int64): int64 { return d[i]; }\nfn main(): int64 { var data: int64[16]; var t := data[2..8]; return lies(t, 9); }\n' > "$TMP/bc.lyx"
for z in $ZIELE; do
  if bau ohne.lyx "$z" ""; then lauf "$z" >/dev/null 2>&1; rc=$?; [ "$rc" = 0 ] && ok "ohne Typangabe ($z)" || bad "ohne Typangabe ($z): Pruefung $rc"
  else bad "ohne Typangabe ($z) uebersetzt nicht: $(grep -m2 -i error "$TMP/c.log")"; fi
  if bau bc.lyx "$z" ""; then out="$(lauf "$z" 2>&1)"; rc=$?
    if [ "$rc" = 1 ] && case "$out" in *"index out of bounds"*) true;; *) false;; esac; then ok "@bounds_check(true) an der Ansicht ($z)"
    else bad "@bounds_check(true) ($z): rc $rc '$out'"; fi
  else bad "bc ($z) uebersetzt nicht"; fi
done

# --- #3526: Klassen- und f32-Elemente ------------------------------------------
cat > "$TMP/kw.lyx" <<'E'
unit kw;
pub type K = class { n: int64; pub fn get(): int64 { return self.n; } };
E
cat > "$TMP/kv.lyx" <<'E'
unit main;
import std.ansicht;
import kw;
type C = class { v: int64; w: int64; pub fn sum(): int64 { return self.v + self.w; } };
fn lies(t: Ansicht<C>): int64 { return t[0].v * 100 + t[1].sum(); }
fn setz(t: Ansicht<C>, c: C) { t[0] := c; t[1].w := 77; }
fn f(t: Ansicht<f32>): f64 { t[0] := 2; return t[0] + t[1]; }
fn main(): int64 {
  var ca: C[]; var i: int64 := 0;
  while (i < 4) { var c: C := new C(); c.v := i; c.w := 10; ca.push(c); i := i + 1; }
  var t := ca[1..2];
  if (t[0].v != 1) { return 1; }
  if (t[1].sum() != 12) { return 2; }
  if (lies(t) != 112) { return 3; }
  t[0].v := 9; if (ca[1].v != 9) { return 4; }
  setz(t, ca[3]); if (ca[1].v != 3) { return 5; } if (ca[2].w != 77) { return 6; }
  var cf: [3]C; var d: C := new C(); d.v := 5; d.w := 1; cf[1] := d; cf[2] := ca[3];
  var u: Ansicht<C> := cf[1..2];
  if (u[0].sum() != 6 || u[1].v != 3) { return 7; }
  u[1] := d; if (cf[2].v != 5) { return 8; }
  var g: [4]f32; g[1] := 1.5; g[2] := 2.25;
  var tg := g[1..2]; if (tg[0] + tg[1] != 3.75) { return 9; }
  tg[1] := 0.5; if (g[2] != 0.5) { return 10; }
  var x: f64 := tg[0]; if (x != 1.5) { return 11; }
  if (f(tg) != 2.5) { return 12; }
  if (g[1] != 2.0) { return 13; }
  var gd: f32[] := [1.5, 2.5, 4.5]; var td := gd[1..2]; if (td[0] + td[1] != 7.0) { return 14; }
  var k: K := new K(); k.n := 4; var ks: K[]; ks.push(k); var tk := ks[0..0]; if (tk[0].get() != 4) { return 15; }
  return 0;
}
E
for z in $ZIELE; do
  for fl in "" --runtime-checks; do
    if bau kv.lyx "$z" "$fl"; then lauf "$z" >/dev/null 2>&1; rc=$?
      [ "$rc" = 0 ] && ok "Klassen-/f32-Ansicht ($z $fl)" || bad "Klassen-/f32-Ansicht ($z $fl): Pruefung $rc"
    else bad "Klassen-/f32-Ansicht ($z $fl) uebersetzt nicht: $(grep -m2 -i error "$TMP/c.log")"; fi
  done
done

# --- Grenzen zur Laufzeit, beide Seiten ---------------------------------------
cat > "$TMP/grenze.lyx" <<'E'
unit main;
import std.ansicht;
fn lies(d: Ansicht<int64>, i: int64): int64 { return d[i]; }
fn schreib(d: Ansicht<int64>, i: int64) { d[i] := 1; }
fn main(argc: int64, argv: pchar): int64 {
  var data: int64[16];
  var i: int64 := 0; while (i < 16) { data[i] := i; i := i + 1; }
  var t: Ansicht<int64> := data[2..8];
  if (argc == 1) { return lies(t, 6); }
  if (argc == 2) { return lies(t, 7); }
  if (argc == 3) { schreib(t, 7); return 0; }
  if (argc == 4) { return lies(t, 0 - 1); }
  var hi: int64 := 15 + argc;
  if (argc == 5) { var u: Ansicht<int64> := data[2..hi]; return 0; }
  if (argc == 6) { var u: Ansicht<int64> := data[8..argc-4]; return 0; }
  var lo: int64 := argc - 10;
  if (argc == 7) { var u: Ansicht<int64> := data[lo..2]; return 0; }
  var u1: Ansicht<int64> := data[2..2]; return len(u1) * 10 + u1[0];
}
E
for z in $ZIELE; do
  if bau grenze.lyx "$z" --runtime-checks; then
    lauf "$z" >/dev/null 2>&1; [ $? = 8 ] && ok "teil[6] bei Laenge 7 gueltig ($z)" || bad "teil[6] ($z)"
    lauf "$z" 1 2 3 4 5 6 7 >/dev/null 2>&1; [ $? = 12 ] && ok "data[2..2] hat ein Element ($z)" || bad "data[2..2] ($z)"
    n=2
    for was in "teil[7] lesen" "teil[7] schreiben" "teil[-1]" "data[2..20]" "data[8..2]" "data[-3..2]"; do
      a="$(seq 1 $((n-1)))"
      out="$(lauf "$z" $a 2>&1)"; rc=$?
      if [ "$rc" = 1 ] && case "$out" in *"index out of bounds"*) true;; *) false;; esac; then ok "$was bricht ab ($z)"
      else bad "$was ($z): rc $rc '$out'"; fi
      n=$((n+1))
    done
  else bad "grenze ($z) uebersetzt nicht: $(grep -m2 -i error "$TMP/c.log")"; fi
  # Ohne den Schalter wird nicht geprueft.
  if bau grenze.lyx "$z" ""; then
    out="$(lauf "$z" 1 2>&1)"
    case "$out" in *"index out of bounds"*) bad "ohne --runtime-checks geprueft ($z)";; *) ok "ohne --runtime-checks keine Pruefung ($z)";; esac
  else bad "grenze ohne Schalter ($z) uebersetzt nicht"; fi
done

# --- Beim Uebersetzen abgewiesen ----------------------------------------------
abgewiesen() { # <was> <meldung> <kopf> <rumpf>
  printf 'unit main;\nimport std.ansicht;\n%s\nfn main(): int64 { var data: int64[16]; %s return 0; }\n' "$3" "$4" > "$TMP/q.lyx"
  if bau q.lyx linux ""; then bad "$1 wird angenommen"
  elif grep -q "$2" "$TMP/c.log"; then ok "$1 abgewiesen"
  else bad "$1: andere Meldung: $(grep -m1 -i error "$TMP/c.log")"; fi
}
abgewiesen "data[2..20]" "ausserhalb des Arrays" "" "var t: Ansicht<int64> := data[2..20];"
abgewiesen "data[2..16]" "ausserhalb des Arrays" "" "var t: Ansicht<int64> := data[2..16];"
abgewiesen "data[8..2]" "unter der unteren" "" "var t: Ansicht<int64> := data[8..2];"
abgewiesen "data[-1..2]" "negativ" "" "var t: Ansicht<int64> := data[0-1..2];"
abgewiesen "Rueckgabe l[0..1]" "lokales Array" "fn r(): Ansicht<int64> { var l: int64[4]; return l[0..1]; }" ""
abgewiesen "Rueckgabe Variable" "lokales Array" "fn r(): Ansicht<int64> { var l: int64[4]; var t: Ansicht<int64> := l[0..1]; return t; }" ""
abgewiesen "Rueckgabe durchgereicht" "lokales Array" "fn id(t: Ansicht<int64>): Ansicht<int64> { return t; } fn r(): Ansicht<int64> { var l: int64[4]; return id(l[0..1]); }" ""
# #3526: ohne Typangabe geht es, wenn die Basis bekannt ist; sonst Meldung.
abgewiesen "ohne Typangabe, Basis spaeter global" "Typangabe\|benannten Array" "fn g() { var t := spaet[0..1]; } var spaet: int64[4];" ""
abgewiesen "Struct-Element" "Structs nicht" "type S = struct { a: int64; };" "var s: S[4]; var t := s[0..1];"
abgewiesen "Klasse ohne Methoden" "Structs nicht" "type C = class { a: int64; };" "var s: C[]; var t := s[0..1];"
abgewiesen "push nach Ansicht" "nach einer Ansicht" "" "var d: int64[] := [1,2]; var t := d[0..1]; var i: int64 := 0; while (i < 2) { d.push(i); i := i + 1; }"
abgewiesen "append nach Ansicht" "nach einer Ansicht" "" "var d: int64[] := [1,2]; var t: Ansicht<int64> := d[0..1]; append(d, 3);"
abgewiesen "falscher Elementtyp" "anderem Elementtyp" "" "var t: Ansicht<f64> := data[2..8];"
abgewiesen "falsches Argument" "anderem Elementtyp" "fn g(t: Ansicht<f64>) {}" "g(data[2..8]);"
abgewiesen "Array statt Ansicht" "Ansicht erwartet" "fn g(t: Ansicht<int64>) {}" "g(data);"
abgewiesen "Ansicht statt Array" "keine Ansicht ist" "fn g(t: int64[]) {}" "g(data[1..2]);"
abgewiesen "neu zugewiesen" "nicht neu zugewiesen" "" "var t: Ansicht<int64> := data[1..2]; t := data[3..4];"
abgewiesen "Ansicht von pchar" "benannten Array" "" 'var p: pchar := "abc"c; var t: Ansicht<int64> := p[0..1];'
abgewiesen "Ansicht einer Ansicht" "benannten Array" "" "var t: Ansicht<int64> := data[1..5]; var u: Ansicht<int64> := t[1..2];"
abgewiesen "globale Ansicht" "globale Ansicht" "var gt: Ansicht<int64>;" ""
abgewiesen "push" "waechst und schrumpft nicht" "" "var t: Ansicht<int64> := data[1..2]; push(t, 1);"
abgewiesen "offener Bereich" "offener Bereich" "" "var t: Ansicht<int64> := data[2..];"
abgewiesen "Ansicht ohne Elementtyp" "braucht den Elementtyp" "fn g(t: Ansicht) {}" ""
abgewiesen "eigener Typ Ansicht" "reserviert" "type Ansicht = struct { a: int64; };" ""
abgewiesen "cap()" "keine Kapazitaet" "" "var t: Ansicht<int64> := data[0..1]; var x: int64 := cap(t);"
abgewiesen "dispose" "besitzt nichts" "" "var t: Ansicht<int64> := data[0..1]; dispose(t);"
printf 'unit main;\nfn main(): int64 { var data: int64[16]; g(data[2..8]); return 0; }\nfn g(a: int64) {}\n' > "$TMP/q.lyx"
if bau q.lyx linux ""; then bad "ohne import std.ansicht angenommen"
elif grep -q "import std.ansicht" "$TMP/c.log"; then ok "ohne import std.ansicht: Meldung"
else bad "ohne import: $(grep -m1 -i error "$TMP/c.log")"; fi
# Die Ausnahme haengt am Unit-Namen, nicht am Dateinamen.
printf 'unit main;\ntype Ansicht = struct { a: int64; };\nfn main(): int64 { return 0; }\n' > "$TMP/ansicht.lyx"
if bau ansicht.lyx linux ""; then bad "Datei ansicht.lyx darf Ansicht deklarieren"
elif grep -q "reserviert" "$TMP/c.log"; then ok "Datei ansicht.lyx mit unit main: abgewiesen"
else bad "ansicht.lyx: $(grep -m1 -i error "$TMP/c.log")"; fi
# Gegenseite der Rueckgabe-Regel: eine Ansicht auf einen Parameter darf zurueck.
printf 'unit main;\nimport std.ansicht;\nfn r(d: int64[]): Ansicht<int64> { var t: Ansicht<int64> := d[0..1]; return t; }\nfn main(): int64 { return 0; }\n' > "$TMP/q.lyx"
bau q.lyx linux "" && ok "Rueckgabe auf Parameter angenommen" || bad "Rueckgabe auf Parameter abgewiesen"

# --- Ohne Kopie, an der Wirkung -----------------------------------------------
# Dieselbe Datei, obere Grenze erst zur Laufzeit (argc): 8 gegen 8192 Elemente.
# Eine Kopie waere rund tausendmal teurer; Schranke Faktor 10.
cat > "$TMP/zeit.lyx" <<'E'
unit main;
import std.ansicht;
fn erstes(d: Ansicht<int64>): int64 { return d[0]; }
fn main(argc: int64, argv: pchar): int64 {
  var data: int64[8200]; data[0] := 1;
  var hi: int64 := 7;
  if (argc > 1) { hi := 8191; }
  var s: int64 := 0; var i: int64 := 0;
  while (i < 1000000) { s := s + erstes(data[0..hi]); i := i + 1; }
  if (s != 1000000) { return 1; }
  return 0;
}
E
for z in $ZIELE; do
  if bau zeit.lyx "$z" ""; then
    t0=$(date +%s%N); lauf "$z"; r1=$?; t1=$(date +%s%N); lauf "$z" x; r2=$?; t2=$(date +%s%N)
    k=$(( (t1 - t0) / 1000000 )); g=$(( (t2 - t1) / 1000000 ))
    if [ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$g" -lt $(( 10 * k + 100 )) ]; then ok "ohne Kopie ($z): 8 Elemente ${k} ms, 8192 Elemente ${g} ms"
    else bad "Laufzeit haengt an der Laenge ($z): ${k} ms / ${g} ms, rc $r1/$r2"; fi
  else bad "zeit ($z) uebersetzt nicht"; fi
done

# --- Kein Speicherverbrauch je Erzeugung ---------------------------------------
# Bis zum Fix legte x86 fuer `var a: Ansicht;` je Aufruf 8208 Byte an.
cat > "$TMP/leck.lyx" <<'E'
unit main;
import std.ansicht;
fn erstes(d: Ansicht<int64>): int64 { return d[0]; }
fn main(): int64 {
  var data: int64[8]; data[0] := 1;
  var s: int64 := 0; var i: int64 := 0;
  while (i < 200000) { var t: Ansicht<int64> := data[0..3]; s := s + erstes(t) + erstes(data[0..1]); i := i + 1; }
  if (s != 400000) { return 1; }
  return 0;
}
E
for z in $ZIELE; do
  if bau leck.lyx "$z" ""; then
    ( ulimit -v 1000000; [ "$z" = linux ] || ulimit -v unlimited 2>/dev/null; lauf "$z" >/dev/null 2>&1 ); rc=$?
    [ "$rc" = 0 ] && ok "200000 Ansichten ohne Speicherwachstum ($z)" || bad "Erzeugung in der Schleife ($z): rc $rc"
  else bad "leck ($z) uebersetzt nicht"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
