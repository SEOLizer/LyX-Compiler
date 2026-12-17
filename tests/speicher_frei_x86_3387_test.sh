#!/usr/bin/env bash
# tests/speicher_frei_x86_3387_test.sh -- #3387 (Rest von #3202/#3203) auf x86-64:
#   Punkt 2: `dispose` mit Feld-, Index- und Aufrufoperand, Klassen > 512 Byte;
#   Punkt 4: Heap-Arrays (> 2 KiB, `array<T>`) werden am Blockende zurueckgegeben.
#
# GEMESSEN WIRD DIE WIRKUNG: Spitzenspeicher ueber viele Aufrufe (/usr/bin/time %M),
# Wiederverwendung (dieselbe Adresse kommt zurueck) und BEIDE SEITEN: was die
# Funktion verlassen kann, bleibt stehen (Zugriff danach, sonst SIGSEGV auf einer
# freigegebenen Seite); ein Array-Feld oder Array-Local kommt NICHT in die
# Freiliste einer Klasse.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
ulimit -c 0 2>/dev/null
if [ "$(uname -m)" != "x86_64" ]; then echo "SKIP: nur x86-64"; exit 0; fi

bau() { printf '%s' "$2" > "$TMP/$1.lyx"; timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1; }
lauf() {   # name quelltext [erwartet]
  if ! bau "$1" "$2"; then no "$1" "uebersetzt nicht: $(grep -im1 error "$TMP/$1.log")"; return; fi
  local got; got="$( (ulimit -v 262144; timeout 120 "$TMP/$1" 2>&1) )"
  if [ "$got" = "${3:-}" ]; then ok "$1"; else no "$1" "'$got' erwartet '${3:-}'"; fi
}
schranke() {   # name schrankeKB beschreibung
  local rss; rss="$(/usr/bin/time -f "%M" "$TMP/$1" 2>&1 >/dev/null | tail -1)"
  if [ "$rss" -lt "$2" ] 2>/dev/null; then ok "$3: Spitze ${rss} KB (Schranke $2 KB)"
  else no "$3" "Spitze ${rss} KB, Schranke $2 KB"; fi
}
# Gegenprobe: dasselbe Programm OHNE die Freigabe waechst -- sonst misst die Schranke nichts
waechst() {   # name minKB beschreibung
  local rss; rss="$(/usr/bin/time -f "%M" "$TMP/$1" 2>&1 >/dev/null | tail -1)"
  if [ "$rss" -gt "$2" ] 2>/dev/null; then ok "$3: waechst (${rss} KB > $2 KB)"
  else no "$3" "Spitze nur ${rss} KB (Messung blind)"; fi
}

# --- Punkt 2a: Feldoperand ---------------------------------------------------
lauf feld_wieder 'type N = class { nxt: N; v: int64; fn Create() { self.v := 1; } };
fn main(): int64 {
    var h: N := new N();
    h.nxt := new N();
    h.nxt.v := 77;
    var alt: int64 := h.nxt as int64;
    dispose h.nxt;
    var n: N := new N();
    PrintLn(n as int64 == alt);
    PrintLn(n.v);
    return 0;
}
' "true
1"
lauf feld_schleife 'type N = class { nxt: N; v: int64; fn Create() { self.v := 1; } };
fn main(): int64 {
    var h: N := new N();
    for i := 1 to 300000 { h.nxt := new N(); dispose h.nxt; }
    return 0;
}
'
schranke feld_schleife 2048 "300.000 new/dispose h.nxt (vorher 9 MB)"

# --- Punkt 2b: Aufrufoperand --------------------------------------------------
lauf aufruf_wieder 'type N = class { v: int64; fn Create() { self.v := 1; } };
var letzte: int64 := 0;
fn mk(): N { var x: N := new N(); letzte := x as int64; return x; }
fn main(): int64 {
    dispose mk();
    var n: N := new N();
    PrintLn(n as int64 == letzte);
    return 0;
}
' "true"
lauf aufruf_schleife 'type N = class { v: int64; fn Create() { self.v := 1; } };
fn mk(): N { return new N(); }
fn main(): int64 {
    for i := 1 to 300000 { dispose mk(); }
    return 0;
}
'
schranke aufruf_schleife 2048 "300.000 dispose mk()"

# --- Punkt 2c: Indexoperand ---------------------------------------------------
lauf index_wieder 'type N = class { v: int64; fn Create() { self.v := 1; } };
fn main(): int64 {
    var a: [4]N;
    a[2] := new N();
    var alt: int64 := a[2] as int64;
    dispose a[2];
    var n: N := new N();
    PrintLn(n as int64 == alt);
    return 0;
}
' "true"

# --- Punkt 2d: Klasse > 512 Byte ---------------------------------------------
FELDER=""; for i in $(seq 1 66); do FELDER="$FELDER x$i: int64;"; done
FELDERC=""; for i in $(seq 1 140); do FELDERC="$FELDERC y$i: int64;"; done
lauf gross_wieder "type B = class { $FELDER fn Create() { self.x1 := 1; } };
type C = class { $FELDER $FELDERC fn Create() { self.x1 := 1; } };
fn main(): int64 {
    var b: B := new B();
    b.x66 := 4711;
    var alt: int64 := b as int64;
    dispose b;
    var b2: B := new B();
    PrintLn(b2 as int64 == alt);
    PrintLn(b2.x66);
    PrintLn(b2.x1);
    var c: C := new C();
    var ca: int64 := c as int64;
    dispose c;
    var b3: B := new B();
    PrintLn(b3 as int64 == ca);
    var c2: C := new C();
    PrintLn(c2 as int64 == ca);
    return 0;
}
" "true
0
1
false
true"
lauf gross_schleife "type B = class { $FELDER fn Create() { self.x1 := 1; } };
fn main(): int64 {
    for i := 1 to 300000 { var p: B := new B(); dispose p; }
    return 0;
}
"
schranke gross_schleife 2048 "300.000 new/dispose einer Klasse > 512 Byte (vorher 160 MB)"
bau gross_ohne "type B = class { $FELDER fn Create() { self.x1 := 1; } };
fn main(): int64 {
    for i := 1 to 300000 { var p: B := new B(); }
    return 0;
}
"
waechst gross_ohne 50000 "ohne dispose"

# --- BEIDE SEITEN zu Punkt 2: ein Array-Feld kommt nicht in die Klassenliste --
lauf feld_array 'type N = class { v: int64; fn Create() { self.v := 1; } };
type H = class { items: N[]; fn Create() { } };
fn main(): int64 {
    var h: H := new H();
    h.items := new N[3];
    var arr: int64 := h.items as int64;
    dispose h.items;
    var n: N := new N();
    PrintLn(n as int64 == arr);
    return 0;
}
' "false"

# --- Punkt 4: Heap-Arrays am Blockende ---------------------------------------
lauf arr_gross 'fn f(n: int64): int64 {
    var v: [1000]int64;
    v[0] := n;
    return v[0];
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 100000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "5000050000"
schranke arr_gross 4096 "100.000 x [1000]int64 ohne dispose (vorher 800 MB)"
lauf arr_dyn 'fn g(n: int64): int64 {
    var v: array<int64>;
    push(v, n);
    return v[0];
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 100000 { t := t + g(i); }
    PrintLn(t);
    return 0;
}
' "5000050000"
schranke arr_dyn 4096 "100.000 x array<int64> ohne dispose"
# gewachsen: 5000 push -> der Block wurde mehrfach ersetzt, der letzte wird frei
lauf arr_dyn_wachs 'fn g(n: int64): int64 {
    var v: array<int64>;
    var i: int64 := 0;
    while (i < 5000) { push(v, n + i); i := i + 1; }
    return v[4999] + len(v);
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 20000 { t := t + g(i); }
    PrintLn(t);
    return 0;
}
' "399990000"
schranke arr_dyn_wachs 8192 "20.000 x 5000 push"
# Schleifenrumpf mit break/continue/return: jeder Weg gibt frei
lauf arr_wege 'fn f(n: int64): int64 {
    var i: int64 := 0;
    while (i < 10) {
        var v: [1000]int64;
        v[1] := i;
        i := i + 1;
        if (i == 3) { continue; }
        if (i == 5) { break; }
    }
    var w: array<int64>;
    push(w, 1);
    if (n % 2 == 0) { return w[0]; }
    return 2;
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 50000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "75000"
schranke arr_wege 4096 "break/continue/return"
# Gegenprobe der Messung: wer das Array hinausgibt, behaelt es -> waechst
lauf arr_flucht_waechst 'var halt: int64 := 0;
fn f(n: int64): int64 {
    var v: [1000]int64;
    v[0] := n;
    halt := v as int64;
    return v[0];
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 20000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "200010000"
waechst arr_flucht_waechst 50000 "Array verlaesst den Rahmen"
# Flucht: Zeiger lebt nach der Funktion weiter (freigegeben waere die Seite unmapped)
lauf arr_flucht 'var halt: int64 := 0;
var rest: int64 := 0;
fn a(n: int64): int64 { var v: [1000]int64; v[0] := n; v[999] := n + 1; halt := v as int64; return 0; }
fn fuell(p: int64[], n: int64): int64 { p[5] := n; return 0; }
fn b(n: int64): int64 { var v: [1000]int64; fuell(v, n); rest := v as int64; return 0; }
fn c(n: int64): int64 { var v: array<int64>; push(v, n); push(v, n + 1); return v as int64; }
fn main(): int64 {
    a(10); b(20);
    var cp: int64 := c(30);
    PrintLn(peek64(halt + 16));
    PrintLn(peek64(halt + 16 + 999 * 8));
    PrintLn(peek64(rest + 16 + 5 * 8));
    PrintLn(peek64(cp + 16));
    PrintLn(peek64(cp + 24));
    return 0;
}
' "10
11
20
30
31"
# ausdrueckliches dispose davor bleibt harmlos (kein doppeltes munmap)
lauf arr_doppelt 'fn f(n: int64): int64 {
    var v: [1000]int64;
    v[0] := n;
    var r: int64 := v[0];
    dispose v;
    return r;
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 1000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
' "500500"

# --- Punkt 5: @stack_limit mit lokalen Arrays --------------------------------
lauf stack_ok '@stack_limit(65536)
fn f(n: int64): int64 { var v: [100]int64; v[0] := n; return v[0]; }
fn main(): int64 { PrintLn(f(5)); return 0; }
' "5"
if bau stack_eng '@stack_limit(256)
fn f(n: int64): int64 { var v: [100]int64; v[0] := n; return v[0]; }
fn main(): int64 { PrintLn(f(5)); return 0; }
'; then no stack_eng "Rahmen von 800+ Byte uebersetzt unter @stack_limit(256)"; else
  if grep -qi "stack" "$TMP/stack_eng.log"; then ok "stack_eng: Rahmenarray zaehlt gegen @stack_limit (Ablehnung)"; else no stack_eng "Ablehnung ohne Stapelmeldung: $(grep -im1 error "$TMP/stack_eng.log")"; fi
fi

# Kettensumme (#2919): zwei Rahmenarrays in der Aufrufkette zaehlen zusammen
lauf stack_kette_ok 'fn g(): int64 { var w: [100]int64; w[0] := 1; return w[0]; }
@stack_limit(4000)
fn f(): int64 { var v: [100]int64; v[0] := 2; return g() + v[0]; }
fn main(): int64 { PrintLn(f()); return 0; }
' "3"
if bau stack_kette 'fn g(): int64 { var w: [100]int64; w[0] := 1; return w[0]; }
@stack_limit(1500)
fn f(): int64 { var v: [100]int64; v[0] := 2; return g() + v[0]; }
fn main(): int64 { PrintLn(f()); return 0; }
'; then no stack_kette "Kette von 2 x 800 Byte uebersetzt unter @stack_limit(1500)"; else
  if grep -q "Aufrufkette" "$TMP/stack_kette.log"; then ok "stack_kette: Kettensumme der Rahmenarrays wird abgelehnt"; else no stack_kette "Ablehnung ohne Kettenmeldung"; fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: dispose-Operanden, grosse Klassen und Heap-Arrays am Blockende (#3387)"
