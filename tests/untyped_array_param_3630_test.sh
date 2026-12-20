#!/usr/bin/env bash
# tests/untyped_array_param_3630_test.sh — #3630: Ein Parameter `array` ohne
# Elementtyp weist Argumente aus Feldern und aus Aufrufergebnissen laut ab, weil
# deren Elementtyp nicht sicher bestimmbar ist (bewusst strikt, ebnf.md). Wirkung
# gemessen: Abweisung mit Meldung und rc != 0 (vorher und nachher gleich). Gegenproben:
# ein lokales Array nimmt der Parameter an und druckt 7; ein Parameter array<int64>
# nimmt ein lokales Array an und druckt 7. (Feldargument an array<T> ist ein eigener
# Defekt — Segfault —, daher nicht als Gegenprobe benutzt.)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$2") >"$TMP/log" 2>&1; echo $?; }

printf 'unit main;\nstruct H { a: int64[3]; }\nfn zeige(a: array) { PrintLn(a[1]); }\nfn main(): int64 { var h: H; h.a[1] := 7; zeige(h.a); return 0; }\n' > "$TMP/feld.lyx"
rc=$(bau "$TMP/feld.lyx" "$TMP/feld.bin")
if [ "$rc" != 0 ] && grep -q "Parameter .array. ohne Elementtyp" "$TMP/log"; then ok "Feldargument an array ohne Elementtyp: laut abgewiesen"
else no "Feldargument an array ohne Elementtyp (rc=$rc)"; fi

printf 'unit main;\nfn gib(): int64[3] { var r: int64[3]; r[1] := 7; return r; }\nfn zeige(a: array) { PrintLn(a[1]); }\nfn main(): int64 { zeige(gib()); return 0; }\n' > "$TMP/aufruf.lyx"
rc=$(bau "$TMP/aufruf.lyx" "$TMP/aufruf.bin")
if [ "$rc" != 0 ] && grep -q "Parameter .array. ohne Elementtyp" "$TMP/log"; then ok "Aufrufergebnis an array ohne Elementtyp: laut abgewiesen"
else no "Aufrufergebnis an array ohne Elementtyp (rc=$rc)"; fi

printf 'unit main;\nfn zeige(a: array) { PrintLn(a[1]); }\nfn main(): int64 { var s: int64[3]; s[1] := 7; zeige(s); return 0; }\n' > "$TMP/lokal.lyx"
rc=$(bau "$TMP/lokal.lyx" "$TMP/lokal.bin")
if [ "$rc" = 0 ] && [ "$("$TMP/lokal.bin")" = "7" ]; then ok "lokales int-Array an array: angenommen, druckt 7"
else no "lokales int-Array an array (rc=$rc)"; fi

printf 'unit main;\nfn zeige(a: array<int64>) { PrintLn(a[1]); }\nfn main(): int64 { var s: int64[3]; s[1] := 7; zeige(s); return 0; }\n' > "$TMP/typed.lyx"
rc=$(bau "$TMP/typed.lyx" "$TMP/typed.bin")
if [ "$rc" = 0 ] && [ "$("$TMP/typed.bin")" = "7" ]; then ok "array<int64> nimmt lokales int-Array an, druckt 7"
else no "array<int64> nimmt lokales int-Array an (rc=$rc)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
