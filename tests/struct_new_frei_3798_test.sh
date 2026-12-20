#!/usr/bin/env bash
# tests/struct_new_frei_3798_test.sh — #3798: `new S[n]` mit Wert-Structs > 8 Byte
# (nur skalare Felder) geht am Blockende zurueck (vorher ein Block je Aufruf,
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
Q="${QEMU_ARM64:-qemu-aarch64}"
if command -v "$Q" >/dev/null 2>&1 && "$LYXC" "$TMP/push.lyx" --target=arm64 --std-path="$ROOT" -o "$TMP/pu" >"$TMP/log" 2>&1; then
    "$Q" -strace "$TMP/pu" > "$TMP/st" 2>&1
    m="$(grep -o 'mmap(NULL,[0-9]*' "$TMP/st" | tail -1 | cut -d, -f2)"
    u="$(grep -o 'munmap([0-9a-fx]*,[0-9]*' "$TMP/st" | tail -1 | cut -d, -f2)"
    # die Anlage rundet auf 16; freigegeben wird cap*24+16
    [ -n "$u" ] && [ $((m - u)) -ge 0 ] && [ $((m - u)) -lt 16 ] && ok "arm64 push gibt die volle Laenge zurueck" || no "arm64 push: belegt $m, frei $u"
else echo "SKIP arm64 push"; fi
lauf x86_64 ""
lauf arm64 "${QEMU_ARM64:-qemu-aarch64}"
lauf riscv64 "${QEMU_RISCV64:-qemu-riscv64}"
echo "struct_new_frei_3798: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
