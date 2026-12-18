#!/usr/bin/env bash
# tests/matrix_klasse_frei_3476_test.sh -- #3476 (Teil): x86-64 gibt die
# Element-Objekte eines lokalen `[N][M]Klasse` am Blockende zurueck, wenn nur
# `a[i][j].f` vorkommt. Vorher 18 MB nach 300000 Aufrufen. Gegenseite: ein
# Element, das die Funktion als Wert verlaesst, darf NICHT wiederverwendet werden.
# (Die IR-Ziele kennen kein [N][M]T.)
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
[ "$(uname -m)" = "x86_64" ] || { echo "SKIP: nur x86-64"; exit 0; }
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/frei.lyx" <<'EOL'
type K = class { w: int64; fn Create() { self.w := 1; } };
fn f(i: int64): int64 { var a: [2][2]K; a[1][1].w := i; return a[1][1].w + a[0][0].w; }
fn main(): int64 {
    var s: int64 := 0;
    for i := 1 to 300000 { s += f(i); }
    PrintLn(s);
    return 0;
}
EOL
cat > "$T/flucht.lyx" <<'EOL'
type K = class { w: int64; fn Create() { self.w := 1; } };
fn gib(v: int64): K { var a: [2][2]K; a[1][0].w := v; var x: K := a[1][0]; return x; }
fn zeile(v: int64): K { var a: [2][2]K; a[0][1].w := v; var z: K := a[0][1]; return z; }
fn main(): int64 {
    var p: K := gib(5);
    var q: K := zeile(6);
    var r: K := gib(7);
    PrintLn(p.w); PrintLn(q.w); PrintLn(r.w);
    return 0;
}
EOL
lauf() { "$LYXC" --std-path=. "$T/$1.lyx" -o "$T/$1" > "$T/$1.log" 2>&1 || { AUS="BAU: $(tail -3 "$T/$1.log")"; return 1; }
         AUS="$(/usr/bin/time -o "$T/$1.rss" -f %M "$T/$1" 2>&1)"; RSS=$(tail -1 "$T/$1.rss"); }
lauf frei; [ "$AUS" = "45000150000" ] && [ "$RSS" -lt 4000 ] && ok "[2][2]K: Objekte zurueckgegeben (${RSS} KB)" || nok "[2][2]K frei" "'$AUS' ${RSS:-?} KB"
lauf flucht; [ "$AUS" = $'5\n6\n7' ] && ok "[2][2]K: entkommende Elemente bleiben" || nok "Flucht" "'$AUS'"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
