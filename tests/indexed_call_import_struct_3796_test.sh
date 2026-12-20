#!/usr/bin/env bash
# tests/indexed_call_import_struct_3796_test.sh — #3796 (Rest aus #3632):
# `tab[i](..)` auf ein importiertes Array mit Struct- oder Klassen-Elementen
# uebersetzte und faultete (rc 139). Gegenseite: ein fn-Typ-Array bleibt rufbar.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

for art in 'struct { a: int64; }' 'class { a: int64; b: int64; }'; do
    printf 'unit ta;\npub type S = %s;\npub var T: S[2];\n' "$art" > "$TMP/ta.lyx"
    printf 'import ta;\nfn main(): int64 { T[0](1); return 0; }\n' > "$TMP/m.lyx"
    if "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/bin" >"$TMP/log" 2>&1; then no "${art%% *}: angenommen"
    elif grep -q '#3632' "$TMP/log"; then ok "${art%% *}: gemeldet"
    else no "${art%% *}: andere Meldung"; fi
done
printf 'unit ta;\npub type F = fn(int64): int64;\npub var T: F[2];\n' > "$TMP/ta.lyx"
printf 'import ta;\nfn d(x: int64): int64 { return x * 2; }\nfn main(): int64 { T[0] := d; var v: int64 := T[0](21); PrintLn(v); return 0; }\n' > "$TMP/m.lyx"
if "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/bin" >"$TMP/log" 2>&1 && [ "$("$TMP/bin")" = 42 ]; then ok "fn-Typ-Array rufbar"; else no "fn-Typ-Array"; fi
echo "indexed_call_import_struct_3796: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
