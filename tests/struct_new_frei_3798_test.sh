#!/usr/bin/env bash
# tests/struct_new_frei_3798_test.sh — #3798: `new S[n]` mit Wert-Structs > 8 Byte
# (auch mit Aggregatfeldern, #3812) geht am Blockende zurueck (vorher ein Block je Aufruf,
# 2000 Aufrufe -> Absturz unter dem Speicherdeckel). Gegenseite: ein als Wert
# herausgegebenes Element bleibt nach weiteren Belegungen gueltig.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/leck.lyx" <<'LYX'
type S = struct { a: int64; b: int64; c: int64; d: int64; };
fn f(): int64 { var arr: S[] := new S[4096]; arr[1].a := 1; return arr[1].a; }
fn main(): int64 {
    var i: int64 := 0; var s: int64 := 0;
    while (i < 2000) { s := s + f(); i := i + 1; }
    PrintLn(s); return 0;
}
LYX
cat > "$TMP/entweicht.lyx" <<'LYX'
type S = struct { a: int64; b: int64; };
var g: S;
fn zurueck(): S { var arr: S[] := new S[64]; arr[1].a := 11; return arr[1]; }
fn global() { var arr: S[] := new S[64]; arr[1].a := 22; g := arr[1]; }
fn neu(): int64 { var arr: S[] := new S[64]; arr[1].a := 99; return arr[1].a; }
fn main(): int64 {
    var r: S := zurueck(); global();
    var x: int64 := neu(); var y: int64 := neu();
    var v: int64 := r.a; PrintLn(v); v := g.a; PrintLn(v);
    return 0;
}
LYX

lauf() {   # <ziel> <emulator>
    local t="$1" q="$2" out rc
    [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $t ($q fehlt)"; return; }
    if "$LYXC" "$TMP/leck.lyx" --target="$t" --std-path="$ROOT" -o "$TMP/l" >"$TMP/log" 2>&1; then
        if [ -z "$q" ]; then
            out="$(ulimit -v 120000; "$TMP/l" 2>&1)"; rc=$?
            [ "$rc" = 0 ] && [ "$out" = 2000 ] && ok "$t Block geht zurueck" || no "$t Block bleibt: rc=$rc $out"
        else
            # qemu braucht selbst viel Adressraum: am Systemaufruf zaehlen.
            out="$($q -strace "$TMP/l" 2>&1 | grep -c 'munmap(')"
            [ "$out" -ge 2000 ] && ok "$t Block geht zurueck" || no "$t Block bleibt: $out munmap"
        fi
    else no "$t leck baut nicht"; fi
    if "$LYXC" "$TMP/entweicht.lyx" --target="$t" --std-path="$ROOT" -o "$TMP/e" >"$TMP/log" 2>&1; then
        out="$($q "$TMP/e" 2>&1)"; rc=$?
        [ "$rc" = 0 ] && [ "$out" = "$(printf '11\n22')" ] && ok "$t entweichende Elemente gueltig" || no "$t entweicht rc=$rc: $out"
    else no "$t entweicht baut nicht"; fi
}
# push auf `var a: S[];` (IR): freigegebene Laenge = belegte Laenge
printf 'type S = struct { a: int64; b: int64; c: int64; };\nfn main(): int64 { var arr: S[]; var s: S; s.a := 1; var i: int64 := 0; while (i < 2000) { arr.push(s); i := i + 1; } var v: int64 := arr[1999].a; PrintLn(v); return 0; }\n' > "$TMP/push.lyx"
Q="${QEMU_ARM64:-false}"
if command -v "$Q" >/dev/null 2>&1 && "$LYXC" "$TMP/push.lyx" --target=arm64 --std-path="$ROOT" -o "$TMP/pu" >"$TMP/log" 2>&1; then
    "$Q" -strace "$TMP/pu" > "$TMP/st" 2>&1
    m="$(grep -o 'mmap(NULL,[0-9]*' "$TMP/st" | tail -1 | cut -d, -f2)"
    u="$(grep -o 'munmap([0-9a-fx]*,[0-9]*' "$TMP/st" | tail -1 | cut -d, -f2)"
    # die Anlage rundet auf 16; freigegeben wird cap*24+16
    [ -n "$u" ] && [ $((m - u)) -ge 0 ] && [ $((m - u)) -lt 16 ] && ok "arm64 push gibt die volle Laenge zurueck" || no "arm64 push: belegt $m, frei $u"
else echo "SKIP arm64 push"; fi
# verschachteltes Struct: kein Teil-munmap (Block bleibt), Werte stimmen
sed 's/^type S = .*$/type I = struct { x: int64; y: int64; };\ntype S = struct { a: int64; i: I; };/' "$TMP/push.lyx" > "$TMP/nest.lyx"
if command -v "$Q" >/dev/null 2>&1 && "$LYXC" "$TMP/nest.lyx" --target=arm64 --std-path="$ROOT" -o "$TMP/ne" >"$TMP/log" 2>&1; then
    "$Q" -strace "$TMP/ne" > "$TMP/st" 2>&1
    z="$(grep 'mmap(NULL,' "$TMP/st" | tail -1)"
    m="$(echo "$z" | grep -o 'mmap(NULL,[0-9]*' | cut -d, -f2)"
    a="$(echo "$z" | grep -o '0x[0-9a-f]*$')"
    u="$(grep -o "munmap($a,[0-9]*" "$TMP/st" | tail -1 | cut -d, -f2)"
    # der letzte Block bleibt ganz liegen oder geht ganz zurueck
    [ -n "$a" ] && { [ -z "$u" ] || [ $((m - u)) -lt 16 ]; } && ok "arm64 verschachtelt: keine Teilfreigabe" || no "arm64 verschachtelt: belegt $m, frei $u"
else echo "SKIP arm64 verschachtelt"; fi
# Bindung eines inline liegenden Klassen-Elements wird abgewiesen, Struct und Kopie nicht
printf 'type K = class { a: int64; b: int64; };\nfn main(): int64 { var arr: K[] := new K[2]; var w: K := new K(); w := arr[0]; return 0; }\n' > "$TMP/bind.lyx"
if "$LYXC" "$TMP/bind.lyx" --std-path="$ROOT" -o "$TMP/bi" >"$TMP/log" 2>&1; then no "w := arr[0] angenommen"
elif grep -q '#3798' "$TMP/log"; then ok "w := arr[0] gemeldet"; else no "w := arr[0]: andere Meldung"; fi
printf 'type S = struct { a: int64; b: int64; };\ntype K = class { a: int64; b: int64; };\nfn main(): int64 { var s: S[] := new S[2]; var t: S; t := s[0]; var arr: K[] := new K[2]; arr[0].a := 5; arr[1] := arr[0]; var z: K := arr[1]; var v: int64 := z.a; PrintLn(v); return 0; }\n' > "$TMP/kop.lyx"
if "$LYXC" "$TMP/kop.lyx" --std-path="$ROOT" -o "$TMP/ko" >"$TMP/log" 2>&1 && [ "$("$TMP/ko")" = 5 ]; then ok "Kopierformen bleiben"; else no "Kopierformen"; fi
lauf x86_64 ""
lauf arm64 "${QEMU_ARM64:-false}"
lauf riscv64 "${QEMU_RISCV64:-false}"
# #3812: Aggregatfelder. Seite 1: der Block geht trotzdem zurueck (vorher blieb er).
cat > "$TMP/agg_leck.lyx" <<'LYX'
type I = struct { x: int64; y: int64; };
type S = struct { a: int64; i: I; xs: int64[4]; };
type K = struct { i: J; };
type J = struct { v: int64; };
fn frei() { var arr: S[] := new S[4096]; arr[1].a := 1; arr[1].i.x := 2; arr[1].xs[2] := 3; var v: int64 := arr[1].i.x + arr[1].xs[2] + len(arr[1].xs); if (v != 9) { PrintLn("FALSCH"c); } }
fn push1() { var arr: S[]; var s: S; s.i.y := 1; var j: int64 := 0; while (j < 500) { push(arr, s); j += 1; } if (arr[499].i.y != 1) { PrintLn("FALSCH"c); } }
fn klein() { var arr: K[] := new K[9000]; arr[1].i.v := 1; }
fn main(): int64 { var n: int64 := 0; while (n < 2000) { frei(); push1(); klein(); n += 1; } PrintLn("ok"c); return 0; }
LYX
# Seite 2: `a[i].aggregat` als Wert (return, Global, Zuweisung, Kopie, Argument) haelt den Block.
cat > "$TMP/agg_wert.lyx" <<'LYX'
type I = struct { x: int64; y: int64; };
type S = struct { a: int64; i: I; };
type K = struct { i: J; };
type J = struct { v: int64; };
var g: I;
fn z(): I { var arr: S[] := new S[4096]; arr[1].i.x := 11; return arr[1].i; }
fn w() { var arr: S[] := new S[4096]; arr[1].i.x := 22; g := arr[1].i; }
fn d(): int64 { var k: I; if (1 == 1) { var arr: S[] := new S[4096]; arr[1].i.x := 33; k := arr[1].i; } var n: S[] := new S[4096]; n[1].i.x := 99; return k.x; }
fn e(): int64 { var k: I; if (1 == 1) { var arr: S[] := new S[4096]; arr[1].i.x := 44; var q: I := arr[1].i; k := q; } var n: S[] := new S[4096]; n[1].i.x := 99; return k.x; }
fn id(p: I): I { return p; }
fn f(): int64 { var k: I; if (1 == 1) { var arr: S[] := new S[4096]; arr[1].i.x := 55; k := id(arr[1].i); } var n: S[] := new S[4096]; n[1].i.x := 99; return k.x; }
fn kk(): J { var arr: K[] := new K[9000]; arr[1].i.v := 66; return arr[1].i; }
fn main(): int64 { var p: I := z(); w(); var j: J := kk(); var n: S[] := new S[4096]; n[1].i.x := 99; var m: K[] := new K[9000]; m[1].i.v := 98; PrintInt(p.x); PrintInt(g.x); PrintInt(d()); PrintInt(e()); PrintInt(f()); PrintInt(j.v); return 0; }
LYX
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
    set -- $z; q="$2"; [ "$q" = - ] && q=""
    [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $1 Aggregat ($q fehlt)"; continue; }
    if "$LYXC" "$TMP/agg_leck.lyx" --target="$1" --std-path="$ROOT" -o "$TMP/al" >"$TMP/log" 2>&1; then
        if [ -z "$q" ]; then
            out="$(ulimit -v 200000; "$TMP/al" 2>&1)"; rc=$?
            [ "$rc" = 0 ] && [ "$out" = ok ] && ok "$1 Aggregat-Block geht zurueck" || no "$1 Aggregat-Block bleibt: rc=$rc $out"
        else
            out="$($q -strace "$TMP/al" 2>&1 | grep -c 'munmap(')"
            [ "$out" -ge 6000 ] && ok "$1 Aggregat-Block geht zurueck" || no "$1 Aggregat-Block bleibt: $out munmap"
        fi
    else no "$1 agg_leck baut nicht"; fi
    if "$LYXC" "$TMP/agg_wert.lyx" --target="$1" --std-path="$ROOT" -o "$TMP/aw" >"$TMP/log" 2>&1; then
        out="$($q "$TMP/aw" 2>&1)"; rc=$?
        [ "$rc" = 0 ] && [ "$out" = 112233445566 ] && ok "$1 entweichendes Aggregat gueltig" || no "$1 Aggregat entweicht rc=$rc: $out"
    else no "$1 agg_wert baut nicht"; fi
done
# #3812: `a[i].f[j]` als Wert (f ein Array von Structs) haelt den Block ebenso. Nur IR-Ziele:
# x86 stuerzt bei einem Struct-Array-Feld im inline liegenden Element schon beim Schreiben ab.
cat > "$TMP/agg_idx.lyx" <<'LYX'
type J = struct { v: int64; };
type S = struct { a: int64; ys: J[2]; m: [2][3]int64; i: J; };
var g: J;
fn a(): J { var arr: S[] := new S[4096]; arr[1].ys[0].v := 11; return arr[1].ys[0]; }
fn b() { var arr: S[] := new S[4096]; arr[1].ys[0].v := 22; g := arr[1].ys[0]; }
fn main(): int64 { var p: J := a(); b(); var q: J := a(); var n: S[] := new S[4096]; n[1].ys[0].v := 99; n[1].i.v := 98; PrintInt(p.v); PrintInt(g.v); PrintInt(q.v); return 0; }
LYX
for z in "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
    set -- $z
    command -v "$2" >/dev/null 2>&1 || { echo "SKIP $1 Element-Array ($2 fehlt)"; continue; }
    if "$LYXC" "$TMP/agg_idx.lyx" --target="$1" --std-path="$ROOT" -o "$TMP/ai" >"$TMP/log" 2>&1; then
        out="$($2 "$TMP/ai" 2>&1)"; rc=$?
        [ "$rc" = 0 ] && [ "$out" = 112211 ] && ok "$1 entweichendes Array-Element gueltig" || no "$1 Array-Element entweicht rc=$rc: $out"
    else no "$1 agg_idx baut nicht"; fi
done
echo "struct_new_frei_3798: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
