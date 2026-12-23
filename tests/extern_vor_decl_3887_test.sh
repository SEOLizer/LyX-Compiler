#!/usr/bin/env bash
# tests/extern_vor_decl_3887_test.sh — #3887: Aufruf oberhalb der `extern fn`-
# Deklaration, in importierter Unit (haengte) und Hauptdatei (Abbruch).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/u.lyx" <<'LYX'
unit u;
pub fn vorher(): int64 { var s: pchar := "abc"; return strlen(s); }
pub fn halb(): int64 { var x: f64 := sqrt(16.0); return x as int64; }
extern fn strlen(s: pchar): int64 link "libc.so.6";
@cap(system.exit)
extern fn sqrt(x: f64): f64 link "libm.so.6";
LYX
printf 'import u;\nfn main(): int64 { PrintLn(vorher()); PrintLn(halb()); return 0; }\n' > "$TMP/m.lyx"
printf 'fn main(): int64 { PrintLn(strlen("abcd")); return 0; }\nextern fn strlen(s: pchar): int64 link "libc.so.6";\n' > "$TMP/h.lyx"

lauf() { # name quelle soll
    local aus
    if ! "$LYXC" "$TMP/$2" -I "$TMP" --std-path="$ROOT" -o "$TMP/$1" >"$TMP/c.log" 2>&1; then
        no "$1: uebersetzt nicht"; tail -5 "$TMP/c.log"; return; fi
    aus="$(ulimit -v 4000000; timeout 10 "$TMP/$1" 2>&1)"
    if [ "$aus" = "$3" ]; then ok "$1"; else no "$1: '$aus' (rc $?)"; fi
}
lauf unit m.lyx $'3\n4'
lauf hauptdatei h.lyx 4
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
