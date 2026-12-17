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

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
