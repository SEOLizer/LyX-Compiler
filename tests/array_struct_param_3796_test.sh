#!/usr/bin/env bash
# tests/array_struct_param_3796_test.sh — #3796: `T[N]` (Zeiger-Slots) und
# `T[]`/`array<T>` (inline) mit Struct-Elementen sind als Parameter nicht
# austauschbar. Vorher las der Aufgerufene still Adressen (Ausgabe 132830651584514
# statt 6). Beide Seiten: gleiche Form laeuft, gemischte Form wird abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

prog() {   # <elementtyp> <paramtyp> <argtyp>
    printf '%s\nfn summe(x: %s): int64 { return x[0].a + x[1].b + len(x); }\nfn main(): int64 {\n    var ar: %s; var p: P; p.a := 3; p.b := 4; ar[0] := p; ar[1] := p;\n    PrintLn(summe(ar)); return 0;\n}\n' "$1" "$2" "$3" > "$TMP/p.lyx"
}
gleich() {   # <elementtyp> <paramtyp> <argtyp>
    prog "$@"; rm -f "$TMP/bin"
    if "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/bin" >"$TMP/log" 2>&1 && [ "$("$TMP/bin")" = 9 ]; then ok "gleich $2 <- $3"; else no "gleich $2 <- $3"; fi
}
gemischt() {
    prog "$@"; rm -f "$TMP/bin"
    if "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/bin" >"$TMP/log" 2>&1; then no "gemischt $2 <- $3 angenommen"
    elif grep -q '#3796' "$TMP/log"; then ok "gemischt $2 <- $3 gemeldet"
    else no "gemischt $2 <- $3: andere Meldung"; fi
}
S='type P = struct { a: int64; b: int64; };'
K='type P = class { a: int64; b: int64; };'
gleich "$S" 'array<P>' 'array<P> := new P[2]'
gleich "$S" 'P[]'      'P[] := new P[2]'
gleich "$S" 'P[2]'     'P[2]'
gleich "$S" '[2]P'     '[2]P'
gemischt "$S" 'array<P>' 'P[2]'
gemischt "$S" 'P[]'      '[2]P'
gemischt "$S" 'P[2]'     'P[] := new P[2]'
gemischt "$K" 'P[]'      'P[2]'
gemischt "$K" 'P[2]'     'P[] := new P[2]'
# methodenlose Klasse bis 8 Byte ist in beiden Formen eine Referenz -- keine Meldung
printf 'type P = class { a: f32; b: bool; c: char; };\nfn n(x: P[]): int64 { x[1].b := true; if (x[1].b) { return len(x); } return 0; }\nfn main(): int64 { var ar: P[2]; PrintLn(n(ar)); return 0; }\n' > "$TMP/p.lyx"
if "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/bin" >"$TMP/log" 2>&1 && [ "$("$TMP/bin")" = 2 ]; then ok "Klasse 6 Byte nicht abgewiesen"; else no "Klasse 6 Byte abgewiesen"; fi
echo "array_struct_param_3796: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
