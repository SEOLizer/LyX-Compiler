#!/usr/bin/env bash
# tests/speicher_frei_3419_test.sh -- #3419 (Rest von #3387): Speicher, der an
# Ausstiegspfaden haengen blieb.
#   Punkt 3: IR-Weg (arm64, riscv64 unter qemu): break/continue geben lokale Arrays
#            frei -- und fuehren ihre `defer` aus (beides lief dort nicht).
#   Punkt 2: x86-64: ein Wurf, der die Funktion verlaesst, gibt lokale Heap-Arrays
#            frei (der Rahmen-Halt entstand nur bei `defer`).
#
# GEMESSEN WIRD DIE WIRKUNG: Spitzenspeicher (/usr/bin/time %M; qemu-user liefert
# die Gast-Spitze) UND der Gegenbeweis, dass das Programm ohne die Freigabe
# waechst (Schranke misst sonst nichts), dazu die Ausfuehrung der defers.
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
bau() { local q="$1" t="$2" o="$3"; shift 3; "$LYXC" --std-path=. "$q" --target="$t" -o "$o" "$@" > "$o.log" 2>&1; }
# lauf <ziel> <emulator|-> <quelle> <name>  -> setzt AUS (Ausgabe) und RSS (KB)
lauf() {
  local t="$1" emu="$2" q="$3" n="$4" b="$T/$4.$1"
  if ! bau "$q" "$t" "$b"; then AUS="BAU: $(grep -im1 'error\|lyxc:' "$b.log")"; RSS=0; return 1; fi
  local r; r="$( { if [ "$emu" = "-" ]; then /usr/bin/time -f '@@%M' "$b"; else /usr/bin/time -f '@@%M' "$emu" "$b"; fi; } 2>&1 )"
  RSS="$(echo "$r" | sed -n 's/^@@//p' | tail -1)"
  AUS="$(echo "$r" | grep -v '^@@')"
}
schranke() { # ziel emu quelle name schrankeKB erwartet beschr
  lauf "$1" "$2" "$3" "$4" || { nok "$7" "$AUS"; return; }
  if [ "$AUS" != "$6" ]; then nok "$7" "Ausgabe '$AUS' erwartet '$6'"; return; fi
  if [ "$RSS" -lt "$5" ] 2>/dev/null; then ok "$7: Spitze ${RSS} KB (Schranke $5 KB)"
  else nok "$7" "Spitze ${RSS} KB, Schranke $5 KB"; fi
}

# ---------------------------------------------------------------- Punkt 3 ----
cat > "$T/brk.lyx" <<'EOL'
fn main(): int64 {
    var n: int64 := 0;
    for o := 1 to 200000 {
        var i: int64 := 0;
        while i < 1 {
            i += 1;
            var v: [4]int64;
            v[0] := o;
            if v[0] > 0 { n += 1; continue; }
            n += 100;
        }
        for j := 1 to 3 {
            var w: [4]int64;
            w[0] := j;
            if w[0] > 0 { n += 1; break; }
        }
        var k: int64 := 0;
        while k < 5 {
            k += 1;
            var a: array<int64>;
            push(a, k);
            if len(a) > 0 { break; }
        }
    }
    PrintLn(n);
    return 0;
}
EOL
# break in einem switch gilt dem switch: die Freigabe darf nur bis dorthin laufen
cat > "$T/brksw.lyx" <<'EOL'
fn main(): int64 {
    var n: int64 := 0;
    for o := 1 to 200000 {
        var v: [4]int64;
        v[1] := o;
        switch (o % 2) {
            case 0: { var w: [4]int64; w[0] := 1; n += w[0]; break; }
            default: { n += 2; break; }
        }
        n += v[1] - o + 1;
    }
    PrintLn(n);
    return 0;
}
EOL
cat > "$T/dfr.lyx" <<'EOL'
var z: int64 := 0;
fn tick() { z := z + 1; }
fn main(): int64 {
    for i := 1 to 5 {
        defer tick();
        if i == 2 { continue; }
        if i == 4 { break; }
    }
    PrintLn(z);
    var k: int64 := 0;
    while k < 3 {
        k += 1;
        var a: [4]int64;
        a[0] := k;
        defer tick();
        if a[0] == 2 { continue; }
    }
    PrintLn(z);
    return 0;
}
EOL
for z in "arm64 $QEMU_ARM64" "riscv64 $QEMU_RISCV64"; do
  set -- $z
  if [ -z "${2:-}" ]; then echo "HINWEIS: kein qemu fuer $1 -- Punkt 3 dort nicht gemessen"; continue; fi
  schranke "$1" "$2" "$T/brk.lyx" brk 20000 "400000" "break/continue $1: Arrays frei (200000 Durchlaeufe)"
  schranke "$1" "$2" "$T/brksw.lyx" brksw 20000 "500000" "break im switch $1"
  schranke "$1" "$2" "$T/dfr.lyx" dfr 20000 "4
7" "defer bei break/continue $1 (x86-Wert)"
done
# Referenz x86: dieselben Programme, dieselben Werte
if [ "$(uname -m)" = "x86_64" ]; then
  schranke x86_64 - "$T/brk.lyx" brk 20000 "400000" "break/continue x86 (Referenz)"
  schranke x86_64 - "$T/dfr.lyx" dfr 20000 "4
7" "defer bei break/continue x86 (Referenz)"
fi

# ---------------------------------------------------------------- Punkt 2 ----
if [ "$(uname -m)" = "x86_64" ]; then
cat > "$T/thr.lyx" <<'EOL'
fn tief(x: int64): int64 {
    if x > 0 { throw 7; }
    return 0;
}
fn werfer(x: int64): int64 {
    var v: [1000]int64;
    var a: array<int64>;
    push(a, x);
    v[0] := x;
    tief(v[0]);
    return v[0];
}
fn main(): int64 {
    var n: int64 := 0;
    for o := 1 to 20000 {
        try { werfer(o); } catch (e: int64) { n += e; }
    }
    PrintLn(n);
    return 0;
}
EOL
schranke x86_64 - "$T/thr.lyx" thr 5000 "140000" "Wurf aus tieferer Funktion: Heap-Arrays frei (20000 x 8 KB)"
# Gegenseite: ein Array, das die Funktion verlaesst, wird NICHT freigegeben (kein SIGSEGV)
cat > "$T/thr3.lyx" <<'EOL'
var halt: int64 := 0;
fn tief(x: int64): int64 { throw x; }
fn werfer(x: int64): int64 {
    var v: [1000]int64;
    v[3] := 41;
    halt := v as int64;
    tief(x);
    return 0;
}
fn main(): int64 {
    try { werfer(5); } catch (e: int64) { PrintLn(e); }
    var p: int64[] := halt as int64[];
    PrintLn(p[3]);
    return 0;
}
EOL
lauf x86_64 - "$T/thr3.lyx" thr3
[ "$AUS" = "5
41" ] && ok "Wurf: entkommendes Array bleibt stehen" || nok "Wurf Flucht" "$AUS"
# Reihenfolge: Array nach der Wurfstelle wurde nie angemeldet, defer laeuft genau einmal
cat > "$T/thr4.lyx" <<'EOL'
var z: int64 := 0;
fn tick() { z := z + 1; }
fn tief(x: int64): int64 { if x > 0 { throw x; } return 0; }
fn f(x: int64): int64 {
    var v: [1000]int64;
    defer tick();
    v[0] := x;
    tief(x);
    var spaet: array<int64>;
    push(spaet, 1);
    return 0;
}
fn g(x: int64): int64 {
    try { var u: [1000]int64; u[0] := x; tief(x); } catch (e: int64) { return e + 100; }
    return 0;
}
fn main(): int64 {
    var s: int64 := 0;
    for i := 1 to 5000 {
        try { f(i); } catch (e: int64) { s += 1; }
        s += g(1);
    }
    PrintLn(z);
    PrintLn(s);
    return 0;
}
EOL
schranke x86_64 - "$T/thr4.lyx" thr4 5000 "5000
510000" "Wurf: defer genau einmal, Block im try, Array nach der Wurfstelle"
fi

# ---------------------------------------------------------------- Punkt 1 ----
# Downcast: `dispose (b as Gross)` legte den kleinen Block in die Freiliste der GROSSEN
# Klasse -- das naechste `new Gross` schrieb dann in den Nachbarn. Seit #3475 bricht
# schon der falsche Cast ab. Gegenseite: Upcast und gleiche Klasse recyceln weiter.
TYP='type Basis = class { x: int64; fn Create() { self.x := 1; } };
type Gross = class extends Basis { a: int64; b: int64; c: int64; d: int64; e: int64; fn Create() { self.x := 2; } };
type Nachbar = class { v: int64; w: int64; fn Create() { self.v := 111; self.w := 222; } };
'
KOPF='    var b: Basis := new Basis();
    var n: Nachbar := new Nachbar();
'
FUSS='    var g2: Gross := new Gross();
    g2.a := 9; g2.b := 9; g2.c := 9; g2.d := 9; g2.e := 9;
    PrintLn(n.v);
    PrintLn(n.w);
    return 0;
}
'
printf '%s' "$TYP" > "$T/dc_var.lyx"; printf 'fn main(): int64 {\n%s    var g: Gross := b as Gross;\n    dispose g;\n%s' "$KOPF" "$FUSS" >> "$T/dc_var.lyx"
printf '%s' "$TYP" > "$T/dc_cast.lyx"; printf 'fn main(): int64 {\n%s    dispose b as Gross;\n%s' "$KOPF" "$FUSS" >> "$T/dc_cast.lyx"
printf '%s' "$TYP" > "$T/dc_zuw.lyx"; printf 'fn main(): int64 {\n%s    var g: Gross := new Gross();\n    g := b as Gross;\n    dispose g;\n%s' "$KOPF" "$FUSS" >> "$T/dc_zuw.lyx"
cat > "$T/dc_auf.lyx" <<EOL
$TYP
fn main(): int64 {
    var d: Gross := new Gross();
    var a: int64 := d as int64;
    dispose d as Basis;
    var n: Gross := new Gross();   // #4101: Liste der wirklichen Klasse
    PrintLn(n as int64 == a);
    var e: Gross := new Gross();
    var a2: int64 := e as int64;
    dispose e;
    var f: Gross := new Gross();
    PrintLn(f as int64 == a2);
    var h: Basis := new Gross();
    var a3: int64 := h as int64;
    dispose h;
    var i: Gross := new Gross();
    PrintLn(i as int64 == a3);
    return 0;
}
EOL
for z in x86_64:- arm64:"${QEMU_ARM64:-}" riscv64:"${QEMU_RISCV64:-}"; do
  tz="${z%%:*}"; em="${z#*:}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=-; fi
  if [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz -- Punkt 1 dort nicht gemessen"; continue; fi
  for n in dc_var:"Cast in Variable" dc_cast:"Cast als Operand" dc_zuw:"Cast in Zuweisung"; do
    nm="${n%%:*}"; be="${n#*:}"
    # #3475: der falsche Downcast scheitert jetzt an der Pruefung, bevor
    # dispose ueberhaupt laeuft.
    lauf "$tz" "$em" "$T/$nm.lyx" "$nm"
    echo "$AUS" | grep -qx "invalid cast" && ok "Downcast $be [$tz]: bricht laut ab" || nok "Downcast $be [$tz]" "'$AUS'"
  done
  lauf "$tz" "$em" "$T/dc_auf.lyx" dc_auf || { nok "Upcast [$tz]" "$AUS"; continue; }
  [ "$AUS" = "true
true
true" ] && ok "Upcast/gleiche Klasse/Basisvariable recyceln weiter [$tz]" || nok "Upcast [$tz]" "'$AUS'"
done

# ---------------------------------------------------------------- Punkt 5 ----
# Arrays mit Startwert, `new T[n]`, ausdrueckliches `dispose` (IR), Array-Felder (x86 + IR).
# Spitzenspeicher je Ziel; dazu die Gegenseite: was die Funktion verlaesst, wird NICHT
# freigegeben, und ein zweites `dispose` gibt nichts doppelt zurueck.
cat > "$T/lit.lyx" <<'EOL'
fn main(): int64 {
    var s: int64 := 0;
    for o := 1 to 100000 {
        var a: array<int64> := [1, 2, 3, 4, 5];
        var f: [3]int64 := [7, 8, 9];
        s += a[2] + len(a) + f[1] + len(f);
    }
    PrintLn(s);
    return 0;
}
EOL
cat > "$T/neu.lyx" <<'EOL'
fn main(): int64 {
    var s: int64 := 0;
    for o := 1 to 100000 {
        var a: array<int64> := new int64[1000];
        a[5] := o;
        s += a[5] + len(a);
    }
    PrintLn(s);
    return 0;
}
EOL
cat > "$T/disp.lyx" <<'EOL'
fn mk(n: int64): array<int64> {
    var a: array<int64>;
    push(a, n);
    return a;
}
fn main(): int64 {
    var s: int64 := 0;
    for o := 1 to 100000 {
        var a: array<int64> := new int64[1000];
        a[5] := o;
        s += a[5] + len(a);
        dispose a;
        dispose a;
        var b: array<int64> := mk(o);
        s += len(b) + b[0];
        dispose b;
    }
    PrintLn(s);
    return 0;
}
EOL
cat > "$T/feld.lyx" <<'EOL'
type Box = class {
    items: array<int64>;
    n: int64;
    fn Create() { self.n := 1; }
    fn Close() { dispose self.items; }
};
fn main(): int64 {
    var s: int64 := 0;
    for o := 1 to 100000 {
        var b: Box := new Box();
        var t: array<int64>;
        push(t, 1); push(t, 2);
        b.items := t;
        s += len(b.items);
        dispose b.items;
        var c: Box := new Box();
        var u: array<int64> := new int64[1000];
        c.items := u;
        c.Close();
        dispose b;
        dispose c;
    }
    PrintLn(s);
    return 0;
}
EOL
cat > "$T/flucht.lyx" <<'EOL'
fn mk2(n: int64): array<int64> {
    var a: array<int64> := new int64[1000];
    a[0] := n; a[999] := n + 1;
    return a;
}
var halde: array<int64>;
fn merk(n: int64) {
    var a: array<int64> := new int64[2];
    a[0] := n; a[1] := n * 2;
    push(halde, a as int64);
}
fn zwei(): int64 {
    var p: [4]int64;
    var q: [4]int64;
    p[0] := 1; q[0] := 2;
    var r: int64 := p[0] * 10 + q[0];
    dispose p;
    dispose p;
    return r;
}
fn main(): int64 {
    var s: int64 := 0;
    for i := 1 to 2000 {
        var t: array<int64> := mk2(i);
        merk(i);
        s += t[0] + t[999] + 3 * i + 2;
        s += zwei();
    }
    var h: int64 := 0;
    for k := 0 to len(halde) - 1 {
        var e: array<int64> := halde[k] as array<int64>;
        h += e[1];
    }
    PrintLn(s);
    PrintLn(h);
    return 0;
}
EOL
cat > "$T/fluchtl.lyx" <<'EOL'
fn mk(n: int64): array<int64> {
    var a: array<int64> := [n, n + 1, n + 2];
    return a;
}
fn main(): int64 {
    var s: int64 := 0;
    for i := 1 to 2000 {
        var r: array<int64> := mk(i);
        s += r[0] + r[2];
    }
    PrintLn(s);
    return 0;
}
EOL
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-}" "riscv64 ${QEMU_RISCV64:-}"; do
  set -- $z; tz="$1"; em="${2:-}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=-; fi
  if [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz -- Punkt 5 dort nicht gemessen"; continue; fi
  LIMIT=20000; [ "$tz" = x86_64 ] && LIMIT=2000   # x86: Stapelwachstum 5,4 MB soll sichtbar rot werden
  schranke "$tz" "$em" "$T/lit.lyx" lit $LIMIT "1900000" "Arrays mit Startwert [$tz]"
  schranke "$tz" "$em" "$T/neu.lyx" neu 20000 "5100050000" "new T[n] ohne dispose [$tz]"
  schranke "$tz" "$em" "$T/disp.lyx" disp 20000 "10100200000" "ausdrueckliches dispose, doppelt, Aufrufergebnis [$tz]"
  schranke "$tz" "$em" "$T/feld.lyx" feld 20000 "200000" "dispose auf Array-Feld [$tz]"
  lauf "$tz" "$em" "$T/flucht.lyx" flucht || { nok "Flucht/Doppelfreigabe [$tz]" "$AUS"; continue; }
  FL="$AUS"
  # Erwartung rechnerisch: s = sum_i (i + (i+2) + i + (i+1) + 12) = sum(4i + 15) ; h = sum_i 2i
  ex1=$(( 5 * 2000 * 2001 / 2 + 15 * 2000 )); ex2=$(( 2 * 2000 * 2001 / 2 ))
  if [ "$tz" != x86_64 ]; then   # x86 legt ein Literal auf den Stapel: ein Rueckgabewert dort ist ein eigener Befund
    lauf "$tz" "$em" "$T/fluchtl.lyx" fluchtl
    [ "$AUS" = "$(( 2 * 2000 * 2001 / 2 + 2 * 2000 ))" ] && ok "Flucht: zurueckgegebenes Literal-Array bleibt heil [$tz]" || nok "Flucht Literal [$tz]" "'$AUS'"
  fi
  [ "$FL" = "$ex1
$ex2" ] && ok "Flucht: zurueckgegebene und abgelegte Arrays bleiben heil, Doppel-dispose frei [$tz]" || nok "Flucht/Doppelfreigabe [$tz]" "'$FL' erwartet '$ex1 $ex2'"
done

# ---------------------------------------------------------------- Punkt 4 ----
# Elementobjekte von `[N]Klasse`: x86 belegte sie je Slot und gab sie nie zurueck, die IR-Ziele
# belegten sie GAR NICHT (`a[i].x := v` faultete). Jetzt frische, genullte Objekte (ohne Create)
# auf allen Zielen; sie gehen mit dem Array zurueck, wenn der Rumpf jedes Element nur als Basis
# eines Feldzugriffs benutzt (`a[i].f`). Gegenseite: ein Slot, der auf ein FREMDES Objekt zeigt
# oder dessen Element als Wert (Argument, Methodenaufruf) herausgegeben wird, bleibt stehen.
cat > "$T/elm.lyx" <<'EOL'
type P = class { x: int64; y: int64; fn Create() { self.x := 7; } };
fn f(i: int64): int64 {
    var a: [4]P;
    a[1].y := i;
    return a[1].y + a[3].x;
}
fn g(i: int64): int64 {
    var a: [3]P;
    a[2].x := i;
    var s: int64 := a[2].x + len(a);
    dispose a;
    dispose a;
    return s;
}
fn main(): int64 {
    var s: int64 := 0;
    for i := 1 to 100000 { s += f(i) + g(i); }
    PrintLn(s);
    return 0;
}
EOL
cat > "$T/elw.lyx" <<'EOL'
type P = class { x: int64; y: int64; fn Create() { self.x := 7; } };
fn main(): int64 {
    var a: [3]P;
    a[1].y := 5;
    PrintLn(a[0].x);
    PrintLn(a[1].y);
    PrintLn(a[2].x);
    var b: [3]P;
    PrintLn((a as int64) != (b as int64));
    return 0;
}
EOL
cat > "$T/elf.lyx" <<'EOL'
type P = class { x: int64; y: int64;
    fn Create() { self.x := 7; }
    fn Merk() { halde := self; } };
var halde: P;
fn fremd(o: P): int64 {
    var a: [3]P;
    a[0] := o;
    return a[0].y;
}
fn methode(): int64 {
    var a: [3]P;
    a[1].Merk();
    return 0;
}
fn main(): int64 {
    var o: P := new P();
    o.y := 77;
    var r: int64 := 0;
    for i := 1 to 2000 { r += fremd(o); r += methode(); }
    var q: P := new P();
    var w: P := new P();
    var z: P := new P();
    q.y := 1; w.y := 2; z.y := 3;
    halde.y := halde.y + 10;
    PrintLn(r);
    PrintLn(o.y);
    PrintLn(halde.y);
    PrintLn((halde as int64) != (q as int64) && (halde as int64) != (w as int64) && (halde as int64) != (z as int64));
    return 0;
}
EOL
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-}" "riscv64 ${QEMU_RISCV64:-}"; do
  set -- $z; tz="$1"; em="${2:-}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=-; fi
  if [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz -- Punkt 4 dort nicht gemessen"; continue; fi
  lauf "$tz" "$em" "$T/elw.lyx" elw || { nok "[N]Klasse: frische Objekte [$tz]" "$AUS"; }
  [ "$AUS" = "0
5
0
true" ] && ok "[N]Klasse: Slots tragen frische, genullte Objekte [$tz]" || nok "[N]Klasse: frische Objekte [$tz]" "'$AUS'"
  LIMIT=20000; [ "$tz" = x86_64 ] && LIMIT=5000
  schranke "$tz" "$em" "$T/elm.lyx" elm $LIMIT "$(( 5000050000 + 5000050000 + 100000 * 3 ))" "[N]Klasse: Elementobjekte gehen mit dem Array zurueck [$tz]"
  lauf "$tz" "$em" "$T/elf.lyx" elf || { nok "[N]Klasse: fremde Objekte [$tz]" "$AUS"; }
  [ "$AUS" = "154000
77
10
true" ] && ok "[N]Klasse: fremder Slot und herausgegebenes Element bleiben stehen [$tz]" || nok "[N]Klasse: fremde Objekte [$tz]" "'$AUS'"
done

# ------------------------------------------------- Rahmen-Halt und Aufrufe (x86) ----
# Der Halt fuer Heap-Arrays darf weder bei `[N]F := [..]` (Startwert, kein Heap) noch neben einem
# Lambda entstehen: beides stuerzte bei indirekten Aufrufen (7 Argumente, Lambda nach `[2]fn()`) ab.
if [ "$(uname -m)" = "x86_64" ]; then
cat > "$T/halt.lyx" <<'EOL'
type F7 = fn(int64, int64, int64, int64, int64, int64, int64): int64;
fn f7(a0: int64, a1: int64, a2: int64, a3: int64, a4: int64, a5: int64, a6: int64): int64 { return a0 * 10 + a6; }
fn rb(): bool { return true; }
fn rf(): bool { return false; }
fn main(): int64 {
  var u6 := fn(a0: int64, a1: int64, a2: int64, a3: int64, a4: int64, a5: int64): int64 { return a0 + a5; };
  PrintLn(u6(1, 2, 3, 4, 5, 6));
  var d: [2]F7 := [f7, f7];
  PrintLn(d[1](1, 2, 3, 4, 5, 6, 7));
  var t: [2]fn(): bool;
  t[0] := rb; t[1] := rf;
  PrintLn(t[0]()); PrintLn(t[1]());
  return 0;
}
EOL
lauf x86_64 - "$T/halt.lyx" halt
[ "$AUS" = "7
17
true
false" ] && ok "Halt: Array mit Startwert und Heap-Array neben Lambda, indirekte Aufrufe" || nok "Halt/Lambda" "'$AUS'"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
