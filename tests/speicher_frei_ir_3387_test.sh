#!/usr/bin/env bash
# tests/speicher_frei_ir_3387_test.sh -- #3387 Punkt 1: `new`/`dispose` auf dem IR-Weg
# (arm64, riscv64 unter qemu; lyxos/wasm32 am Erzeugnis bzw. unter node).
#
# Vorher holte `new` je Objekt ein eigenes mmap (eine Seite: 200.000 new/dispose =
# 807 MB Spitze) und `dispose` gab nichts zurueck (lowerDispose). Jetzt: Freiliste
# je Groessenklasse wie auf x86 (#3203, tests/speicher_frei_3202_3203_test.sh).
#
# GEMESSEN WIRD DIE WIRKUNG:
#   * Spitzenspeicher (/usr/bin/time %M, qemu-user liefert die Gast-Spitze),
#   * Wiederverwendung: dieselbe Adresse kommt zurueck, GENULLT; ein Objekt einer
#     anderen Groessenklasse bekommt den Block NICHT; ohne dispose nie ein belegter
#     Block (beide Seiten),
#   * Destruktor genau einmal je dispose, vor der Freigabe,
#   * vier Threads auf derselben Freiliste (arm64/riscv64: Sperre in der Zelle).
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null
bau() { local q="$1" t="$2" o="$3"; shift 3; "$LYXC" --std-path=. "$q" --target="$t" -o "$o" "$@" > "$o.log" 2>&1; }

cat > "$T/schleife.lyx" <<'EOL'
type P = class { a: int64; b: int64; fn Create() { self.a := 1; } };
fn main(): int64 {
    for i := 1 to 200000 {
        var p: P := new P();
        dispose p;
    }
    return 0;
}
EOL
cat > "$T/wieder.lyx" <<'EOL'
type P = class { a: int64; b: int64; fn Create() { self.a := 1; } };
type Q = class { a: int64; b: int64; c: int64; d: int64; fn Create() { self.a := 1; } };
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
    var x: P := new P();
    var y: P := new P();
    PrintLn(x as int64 == y as int64);
    return 0;
}
EOL
cat > "$T/destroy.lyx" <<'EOL'
var zaehler: int64 := 0;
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
EOL
cat > "$T/gross.lyx" <<'EOL'
type B = class { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64;
  i: int64; j: int64; k: int64; l: int64; m: int64; n: int64; o: int64; p: int64;
  q: int64; r: int64; s: int64; t: int64; u: int64; v: int64; w: int64; x: int64;
  y: int64; z: int64; a2: int64; b2: int64; c2: int64; d2: int64; e2: int64; f2: int64;
  a3: int64; b3: int64; c3: int64; d3: int64; e3: int64; f3: int64; g3: int64; h3: int64;
  i3: int64; j3: int64; k3: int64; l3: int64; m3: int64; n3: int64; o3: int64; p3: int64;
  a4: int64; b4: int64; c4: int64; d4: int64; e4: int64; f4: int64; g4: int64; h4: int64;
  i4: int64; j4: int64; k4: int64; l4: int64; m4: int64; n4: int64; o4: int64; p4: int64;
  a5: int64; b5: int64;
  fn Create() { self.a := 1; } };
fn main(): int64 {
    for i := 1 to 100000 {
        var p: B := new B();
        p.b5 := i;
        dispose p;
    }
    return 0;
}
EOL
cat > "$T/ohnef.lyx" <<'EOL'
type P = class { a: int64; b: int64; fn Create() { self.a := 1; } };
fn main(): int64 {
    var h: P := new P();
    for i := 1 to 100000 { h := new P(); }
    return 0;
}
EOL
cat > "$T/thr.lyx" <<'EOL'
import std.io;
import std.alloc;
import std.thread;
type N = class { v: int64; w: int64; fn Create() { self.v := 0; } };
var tor: int64 := 0;
var summe: int64 := 0;
fn arbeit(arg: int64): int64 {
  while (atomic_load(@tor) == 0) { cpu_pause(); }
  var i: int64 := 0;
  var o: int64 := 0;
  while (i < 3000) {
    var a: N := new N();
    var b: N := new N();
    if (a.w != 0 || b.w != 0 || a.v != 0 || b.v != 0) { o := atomic_fetch_add(@summe, 1000000); }
    a.v := arg; a.w := arg; b.v := arg; b.w := arg;
    if (a.v != arg || b.w != arg || a == b) { o := atomic_fetch_add(@summe, 1); }
    dispose a;
    dispose b;
    i := i + 1;
  }
  return 0;
}
fn main(): int64 {
  var t0: Thread := ThreadCreate(arbeit as int64, 11);
  var t1: Thread := ThreadCreate(arbeit as int64, 22);
  var t2: Thread := ThreadCreate(arbeit as int64, 33);
  var t3: Thread := ThreadCreate(arbeit as int64, 44);
  var o: int64 := atomic_store(@tor, 1);
  ThreadJoin(t0); ThreadJoin(t1); ThreadJoin(t2); ThreadJoin(t3);
  var s: int64 := atomic_load(@summe);
  PrintStr("summe="); PrintLn(s);
  return 0;
}
EOL
cat > "$T/arrlok.lyx" <<'EOL'
fn f(n: int64): int64 {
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
EOL
cat > "$T/arrdyn.lyx" <<'EOL'
fn g(n: int64): int64 {
    var v: array<int64>;
    push(v, n);
    push(v, n + 1);
    return v[0] + v[1];
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 100000 { t := t + g(i); }
    PrintLn(t);
    return 0;
}
EOL
cat > "$T/arrflucht.lyx" <<'EOL'
var halt: int64 := 0;
var rest: int64 := 0;
fn a(n: int64): int64 { var v: [4]int64; v[0] := n; v[3] := n + 1; halt := v as int64; return 0; }
fn fuell(p: int64[], n: int64): int64 { p[1] := n; return 0; }
fn b(n: int64): int64 { var v: [4]int64; fuell(v, n); rest := v as int64; return 0; }
fn c(n: int64): int64 { var v: array<int64>; push(v, n); push(v, n + 1); return v as int64; }
fn stoer(): int64 {
    var q: [4]int64;
    q[0] := 111; q[1] := 222; q[2] := 333; q[3] := 444;
    var w: array<int64>;
    push(w, 555);
    return q[0] + w[0];
}
fn main(): int64 {
    a(10); b(20);
    var cp: int64 := c(30);
    stoer(); stoer();
    PrintLn(peek64(halt + 16));
    PrintLn(peek64(halt + 16 + 3 * 8));
    PrintLn(peek64(rest + 16 + 1 * 8));
    PrintLn(peek64(cp + 16));
    PrintLn(peek64(cp + 24));
    return 0;
}
EOL
cat > "$T/arrwege.lyx" <<'EOL'
fn f(n: int64): int64 {
    var i: int64 := 0;
    while (i < 3) {
        var v: [4]int64;
        v[1] := i;
        i := i + 1;
    }
    var w: array<int64>;
    push(w, 1);
    if (n % 2 == 0) { return w[0]; }
    return 2;
}
fn main(): int64 {
    var t: int64 := 0;
    for i := 1 to 200000 { t := t + f(i); }
    PrintLn(t);
    return 0;
}
EOL
WIEDER="true
1
0
true
true
false
true
0
false
18
false"

# Speicher in KB (Gast-Spitze)
spitze() { /usr/bin/time -f "%M" "$@" 2>&1 >/dev/null | tail -1; }

pruefe() {   # $1 Ziel, $2 Emulator
  local tz="$1" q="$2"
  if [ -z "$q" ]; then nok "$tz: kein Emulator gefunden (qemu-user)"; return; fi
  for n in schleife wieder destroy gross ohnef arrlok arrdyn arrflucht arrwege; do
    bau "$T/$n.lyx" "$tz" "$T/${n}_$tz" || { nok "$tz $n: uebersetzt nicht" "$(grep -i error "$T/${n}_$tz.log" | head -1)"; return; }
  done
  local rss
  rss=$(spitze "$q" "$T/schleife_$tz")
  [ "$rss" -lt 16000 ] 2>/dev/null && ok "$tz: 200.000 new/dispose, Spitze ${rss} KB (vorher 807 MB)" || nok "$tz: 200.000 new/dispose, Spitze ${rss} KB"
  rss=$(spitze "$q" "$T/gross_$tz")
  [ "$rss" -lt 16000 ] 2>/dev/null && ok "$tz: 100.000 new/dispose einer Klasse > 512 Byte, Spitze ${rss} KB" || nok "$tz: Klasse > 512 Byte, Spitze ${rss} KB"
  # Gegenprobe: ohne dispose waechst der Speicher (der Test misst also etwas)
  rss=$(spitze "$q" "$T/ohnef_$tz")
  [ "$rss" -gt 1500 ] 2>/dev/null && ok "$tz: ohne dispose waechst der Speicher (${rss} KB)" || nok "$tz: ohne dispose waechst nichts (${rss} KB), Messung blind"
  rss=$(spitze "$q" "$T/arrlok_$tz")
  [ "$rss" -lt 16000 ] 2>/dev/null && ok "$tz: 2 Mio Aufrufe mit [4]int64, Spitze ${rss} KB (vorher ~100 MB)" || nok "$tz: lokales [4]int64, Spitze ${rss} KB"
  got=$("$q" "$T/arrlok_$tz" 2>&1)
  [ "$got" = "4000002000000" ] && ok "$tz: lokales Array rechnet richtig" || nok "$tz: lokales Array" "$got"
  rss=$(spitze "$q" "$T/arrdyn_$tz")
  [ "$rss" -lt 16000 ] 2>/dev/null && ok "$tz: 100.000 x array<int64> mit push, Spitze ${rss} KB (vorher ~800 MB)" || nok "$tz: array<int64>, Spitze ${rss} KB"
  rss=$(spitze "$q" "$T/arrwege_$tz")
  [ "$rss" -lt 16000 ] 2>/dev/null && ok "$tz: Schleifenblock und return geben frei, Spitze ${rss} KB" || nok "$tz: Schleifenblock/return, Spitze ${rss} KB"
  got=$("$q" "$T/arrwege_$tz" 2>&1)
  [ "$got" = "300000" ] && ok "$tz: arrwege rechnet richtig" || nok "$tz: arrwege" "$got"
  got=$("$q" "$T/arrflucht_$tz" 2>&1 | tr '\n' ' ')
  [ "$got" = "10 11 20 30 31 " ] && ok "$tz: ein entkommendes Array bleibt unversehrt (nicht in der Freiliste)" || nok "$tz: entkommendes Array" "$got"
  local got; got=$("$q" "$T/wieder_$tz" 2>&1)
  [ "$got" = "$WIEDER" ] && ok "$tz: Wiederverwendung genullt, Groessenklassen getrennt" || nok "$tz: Wiederverwendung" "$(echo "$got" | tr '\n' ' ')"
  bau "$T/thr.lyx" "$tz" "$T/thr_$tz" || { nok "$tz: thr.lyx uebersetzt nicht" "$(grep -i error "$T/thr_$tz.log" | head -1)"; return; }
  local k bad=0
  for k in 1 2 3 4 5 6 7 8 9 10; do
    got=$(timeout 120 "$q" "$T/thr_$tz" 2>&1 | tail -1)
    [ "$got" = "summe=0" ] || { bad=$((bad+1)); echo "  Lauf $k: $got"; }
  done
  [ "$bad" -eq 0 ] && ok "$tz: 4 Threads auf einer Freiliste, 10 von 10 sauber" || nok "$tz: Freiliste unter Threads, $bad von 10 falsch"
  got=$("$q" "$T/destroy_$tz" 2>&1)
  [ "$got" = "5050" ] && ok "$tz: Destruktor je dispose genau einmal (5050)" || nok "$tz: Destruktor" "$got"
}
pruefe arm64 "$QEMU_ARM64"
pruefe riscv64 "$QEMU_RISCV64"

echo "=== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
