#!/usr/bin/env bash
# tests/feldarray_argument_test.sh — ein Struct-Feld als Array-Argument (h.a) an
# einen Parameter array<int64> wird laut abgewiesen. Vorher: rc 0 beim Uebersetzen,
# Speicherzugriffsfehler (rc 139) beim Lauf. Gegenprobe: dasselbe Array ueber eine
# lokale Variable uebergeben druckt 7.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$2") >"$TMP/log" 2>&1; echo $?; }

printf 'unit main;\nstruct H { a: int64[3]; }\nfn zeige(a: array<int64>) { PrintLn(a[1]); }\nfn main(): int64 { var h: H; h.a[1] := 7; zeige(h.a); return 0; }\n' > "$TMP/feld.lyx"
rc=$(bau "$TMP/feld.lyx" "$TMP/feld.bin")
if [ "$rc" != 0 ] && grep -q "Feld als Argument fuer einen Array-Parameter" "$TMP/log"; then ok "Feld als Array-Argument: laut abgewiesen"
else no "Feld als Array-Argument: nicht abgewiesen (rc=$rc)"; fi

printf 'unit main;\nstruct H { a: int64[3]; }\nfn zeige(a: array<int64>) { PrintLn(a[1]); }\nfn main(): int64 { var s: int64[3]; s[1] := 7; zeige(s); return 0; }\n' > "$TMP/lokal.lyx"
rc=$(bau "$TMP/lokal.lyx" "$TMP/lokal.bin")
if [ "$rc" = 0 ] && [ "$("$TMP/lokal.bin")" = "7" ]; then ok "lokales Array an array<int64>: druckt 7"
else no "lokales Array an array<int64> (rc=$rc)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
