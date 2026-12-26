#!/usr/bin/env bash
# tests/speicher_frei_3202_3203_test.sh — lokale Arrays und `dispose` geben
# Speicher zurueck (#3202, #3203).
#
# #3202: jede Ausfuehrung von `var v: [4]int64;` holte einen eigenen mmap-Block
#        (eine Seite) und gab ihn nie zurueck: 2 Mio Aufrufe = 8 GB.
# #3203: `dispose` rief nur Destroy; der Speicher blieb bis zum Programmende
#        belegt (docs/SPEC.md sagt Freigabe zu). new/dispose in einer Schleife
#        wuchs unbegrenzt.
#
# GEMESSEN WIRD DIE WIRKUNG, nicht das Vorhandensein eines Befehls:
#   * Spitzenspeicher unter `ulimit -v` ueber viele Aufrufe (vorher 8 GB bzw.
#     156 MB, jetzt unter 4 MB),
#   * Wiederverwendung: dieselbe Adresse kommt zurueck, und zwar GENULLT
#     (docs/ebnf.md sagt genullte Felder zu, #1848),
#   * BEIDE SEITEN: ein Array, das die Funktion verlassen kann, bleibt auf dem
#     Haufen (sonst laege es in einem gefallenen Rahmen), und ein Objekt einer
#     anderen Groessenklasse bekommt NICHT den freigegebenen Block.
#
# Nur x86-64 (der IR-Weg der anderen Ziele gibt noch nichts frei, siehe #3203).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
ulimit -c 0 2>/dev/null

if [ "$(uname -m)" != "x86_64" ]; then echo "SKIP: nur x86-64"; exit 0; fi

bau() {  # name, quelltext -> $TMP/<name>
  printf '%s' "$2" > "$TMP/$1.lyx"
  timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1
}

# lauf name quelltext erwartete_ausgabe [grenze_kb]
# Das Programm laeuft unter einer Adressraumgrenze (Standard 256 MB): wer
# Speicher je Aufruf behaelt, scheitert daran, statt die Maschine zu fuellen.
lauf() {
  local grenze="${4:-262144}"
  if ! bau "$1" "$2"; then no "$1" "uebersetzt nicht: $(grep -im1 error "$TMP/$1.log")"; return; fi
  local got; got="$( (ulimit -v "$grenze"; timeout 120 "$TMP/$1" 2>&1) )"
  if [ "$got" = "$3" ]; then ok "$1"; else no "$1" "'$got' erwartet '$3'"; fi
}

# Spitzenspeicher (KB) eines schon gebauten Programms
spitze() {
  /usr/bin/time -f "%M" "$TMP/$1" 2>&1 >/dev/null | tail -1
}
schranke() {  # name schrankeKB beschreibung
  if ! command -v /usr/bin/time >/dev/null 2>&1; then return; fi
  local rss; rss="$(spitze "$1")"
  if [ "$rss" -lt "$2" ] 2>/dev/null; then ok "$3: Spitze ${rss} KB (Schranke $2 KB)"
  else no "$3" "Spitze ${rss} KB, Schranke $2 KB"; fi
}

# --- 1. #3202: das Programm aus dem Issue, woertlich ---------------------
lauf lok_issue 'fn f(n: int64): int64 {
    var v: [4]int64;
    v[0] := n;
    v[3] := n;
    return v[0] + v[3];
}

fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 2000000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "4000002000000"
schranke lok_issue 4096 "2 Mio Aufrufe mit [4]int64 (vorher 8 GB)"

# im Schleifenrumpf
lauf lok_schleife 'fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 200000 {
        var v: [4]int64;
        v[1] := i;
        t := t + v[1] + v[0];
    }
    PrintLn(t);
    return 0;
}
' "20000100000"
schranke lok_schleife 4096 "[4]int64 im Schleifenrumpf"

# Das Array ist bei JEDER Ausfuehrung genullt (frischer mmap gab Nullseiten).
lauf lok_genullt 'fn leer(): int64 {
    var z: [4]int64;
    var s: int64 := z[0] + z[1] + z[2] + z[3];
    z[0] := 99; z[3] := 98;
    return s;
}
fn main(): int64 {
    var a: int64 := leer();
    var b: int64 := leer();
    var c: int64 := 0;
    for i := 1 to 3 {
        var w: [4]int64;
        c := c + w[2];
        w[2] := 5;
    }
    PrintLn(a + b + c);
    return 0;
}
' "0"

# len() und Kopf stimmen im Rahmen
lauf lok_len 'fn main(): int64 {
    var v: [6]int64;
    v[5] := 7;
    PrintLn(len(v));
    PrintLn(v[5]);
    return 0;
}
' "6
7"

# --- 2. BEIDE SEITEN: ein Array, das die Funktion verlassen kann ----------
# `put` gibt die Adresse an eine Modulvariable weiter. Laege es im Rahmen,
# ueberschriebe `other` (gleicher Stapelplatz) die Werte.
lauf lok_flucht 'var keep: int64 := 0;
fn put(n: int64): int64 {
    var v: [4]int64;
    v[0] := n; v[1] := n + 1;
    keep := v as int64;
    return len(v);
}
fn other(): int64 {
    var w: [4]int64;
    w[0] := 777; w[1] := 888; w[2] := 999;
    return w[0] + w[1] + w[2];
}
fn main(): int64 {
    var l: int64 := put(5);
    var o: int64 := other();
    PrintLn(peek64(keep + 16));
    PrintLn(peek64(keep + 24));
    PrintLn(o);
    return 0;
}
' "5
6
2664"

# Argument an eine andere Funktion, Rueckgabe, Zuweisung, Lambda: alles Flucht.
lauf lok_flucht2 'var spaeter: int64 := 0;
fn fuell(a: int64[], n: int64): int64 { a[0] := n; a[1] := n * 2; return 0; }
fn viaArg(n: int64): int64 {
    var v: [4]int64;
    fuell(v, n);
    spaeter := v as int64;
    return v[1];
}
fn rueck(n: int64): int64 {
    var v: [4]int64;
    v[0] := n; v[1] := n + 10;
    return v as int64;
}
fn zuw(n: int64): int64 {
    var v: [4]int64;
    v[0] := n; v[1] := n + 20;
    var w: int64 := v as int64;
    return w;
}
fn stoer(): int64 {
    var q: [8]int64;
    q[0] := 111; q[1] := 222; q[2] := 333; q[3] := 444;
    return q[0];
}
fn main(): int64 {
    var a: int64 := viaArg(3);
    var r: int64 := rueck(4);
    var z: int64 := zuw(5);
    stoer();
    PrintLn(a);
    PrintLn(peek64(spaeter + 16));
    PrintLn(peek64(r + 16));
    PrintLn(peek64(r + 24));
    PrintLn(peek64(z + 24));
    return 0;
}
' "6
3
4
14
25"

# --- 3. Ausdrueckliche Freigabe: `dispose` auf einem Array ----------------
# 1000 Elemente passen nicht in den Rahmen (Schranke 2048 Byte): dort bleibt
# die Belegung, `dispose` gibt sie zurueck.
lauf arr_dispose_gross 'fn f(n: int64): int64 {
    var v: [1000]int64;
    v[0] := n;
    var r: int64 := v[0];
    dispose v;
    return r;
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 100000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "5000050000"
schranke arr_dispose_gross 4096 "100.000 x [1000]int64 mit dispose (vorher 794 MB)"

lauf arr_dispose_dyn 'fn f(n: int64): int64 {
    var v: array<int64>;
    push(v, n);
    var r: int64 := v[0];
    dispose v;
    return r;
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 200000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "20000100000"
schranke arr_dispose_dyn 4096 "200.000 x array<int64> mit dispose (vorher 2369 MB)"

# dispose auf einem Array im Rahmen und ein zweites dispose sind harmlos.
lauf arr_dispose_rahmen 'fn main(): int64 {
    var v: [4]int64;
    v[2] := 9;
    dispose v;
    var w: array<int64>;
    push(w, 4);
    dispose w;
    dispose w;
    PrintLn(1);
    return 0;
}
' "1"

# --- 4. #3203: new/dispose ---------------------------------------------------
lauf obj_issue 'type P = class {
    a: int64;
    b: int64;
    fn Create() { self.a := 1; }
};

fn main(): int64 {
    for i := 1 to 5000000 {
        var p: P := new P();
        dispose p;
    }
    return 0;
}
' ""
schranke obj_issue 4096 "5 Mio new/dispose (vorher 153 MB)"

# Wiederverwendung, GENULLT, LIFO, andere Groessenklasse, null, Basisvariable
# (#4101: dispose ueber die Basis gibt den Block an die Liste der WIRKLICHEN Klasse).
lauf obj_wieder 'type P = class {
    a: int64;
    b: int64;
    fn Create() { self.a := 1; }
};
type Q = class {
    a: int64; b: int64; c: int64; d: int64;
    fn Create() { self.a := 1; }
};
type Basis = class { x: int64; fn Create() { self.x := 1; } };
type Abl = class extends Basis { y: int64; z: int64; w: int64; fn Create() { self.x := 2; } };
fn main(): int64 {
    var p: P := new P();
    p.b := 12345;
    var alt: int64 := p as int64;
    dispose p;
    var p2: P := new P();
    PrintLn(p2 as int64 == alt);
    PrintLn(p2.a);
    PrintLn(p2.b);
    var a: P := new P();
    var b: P := new P();
    var aa: int64 := a as int64;
    var bb: int64 := b as int64;
    dispose a; dispose b;
    var c: P := new P();
    var d: P := new P();
    PrintLn(c as int64 == bb);
    PrintLn(d as int64 == aa);
    var q: Q := new Q();
    var qa: int64 := q as int64;
    dispose q;
    var p3: P := new P();
    PrintLn(p3 as int64 == qa);
    var q2: Q := new Q();
    PrintLn(q2 as int64 == qa);
    PrintLn(q2.d);
    var n: P := 0 as P;
    dispose n;
    var ab: Basis := new Abl();
    var aba: int64 := ab as int64;
    dispose ab;
    var neu: Abl := new Abl();
    PrintLn(neu as int64 == aba);
    neu.y := 5; neu.z := 6; neu.w := 7;
    PrintLn(neu.y + neu.z + neu.w);
    return 0;
}
' "true
1
0
true
true
false
true
0
true
18"

# Ohne dispose kommt nie ein belegter Block zurueck.
lauf obj_ohne 'type P = class { a: int64; fn Create() { self.a := 1; } };
fn main(): int64 {
    var x: P := new P();
    var y: P := new P();
    PrintLn(x as int64 == y as int64);
    return 0;
}
' "false"

# Der Destruktor laeuft weiterhin genau einmal je dispose, vor der Freigabe.
lauf obj_destroy 'var zaehler: int64 := 0;
type D = class {
    v: int64;
    fn Create() { self.v := 7; }
    fn Destroy() { zaehler := zaehler + self.v; }
};
fn main(): int64 {
    for i := 1 to 100 {
        var d: D := new D();
        d.v := i;
        dispose d;
    }
    PrintLn(zaehler);
    return 0;
}
' "5050"

# Vier Threads rennen um dieselbe Freiliste: jedes Objekt kommt genullt an und
# gehoert genau einem Thread (a != b, Felder behalten ihren Wert). Ein Treiber-
# Stapel ohne Sperre scheitert hier am ABA-Problem, nicht am Alltag.
lauf obj_threads 'import std.thread;
import std.io;
type N = class { v: int64; w: int64; fn Create() { self.v := 0; } };
pub var summe: Atomic;
fn arbeit(arg: int64): int64 {
  var i: int64 := 0;
  while (i < 100000) {
    var a: N := new N();
    var b: N := new N();
    if (a.w != 0 || b.w != 0 || a.v != 0 || b.v != 0) { AtomicAdd(summe, 1000000); }
    a.v := arg; a.w := arg; b.v := arg; b.w := arg;
    if (a.v != arg || b.w != arg || a == b) { AtomicAdd(summe, 1); }
    dispose a;
    dispose b;
    i := i + 1;
  }
  return 0;
}
fn main(): int64 {
  summe := AtomicNew(0);
  var t0: Thread := ThreadCreate(arbeit, 11);
  var t1: Thread := ThreadCreate(arbeit, 22);
  var t2: Thread := ThreadCreate(arbeit, 33);
  var t3: Thread := ThreadCreate(arbeit, 44);
  ThreadJoin(t0); ThreadJoin(t1); ThreadJoin(t2); ThreadJoin(t3);
  PrintLn(AtomicLoad(summe));
  return 0;
}
' "0" 2000000

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: lokale Arrays und dispose geben Speicher zurueck (#3202, #3203)"
