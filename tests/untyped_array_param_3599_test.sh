#!/usr/bin/env bash
# tests/untyped_array_param_3599_test.sh — #3599: Parameter `array` ohne Elementtyp
# nimmt Ganzzahl-Elemente an. Ein Argument mit Zeichenketten- oder f64-Elementen
# wird laut abgewiesen (vorher: Adresse bzw. Bitmuster, still). Gegenprobe: ein
# Parameter `array<pchar>` nimmt dieselben Zeichenketten an und druckt sie.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$2") 2>&1; }

printf 'unit main;\nfn zeige(a: array) { PrintLn(a[1]); }\nfn main(): int64 { var s := ["ab", "cd"]; zeige(s); return 0; }\n' > "$TMP/str.lyx"
out="$(bau "$TMP/str.lyx" "$TMP/str.bin")"; rc=$?
if [ $rc != 0 ] && grep -q "Parameter .array. ohne Elementtyp" <<<"$out"; then ok "Zeichenketten-Argument an array ohne Elementtyp: laut abgewiesen"
else no "Zeichenketten-Argument an array ohne Elementtyp (rc=$rc)"; fi

printf 'unit main;\nfn zeige(a: array) { PrintLn(a[1]); }\nfn main(): int64 { var f := [1.5, 2.25]; zeige(f); return 0; }\n' > "$TMP/f64.lyx"
out="$(bau "$TMP/f64.lyx" "$TMP/f64.bin")"; rc=$?
if [ $rc != 0 ] && grep -q "Parameter .array. ohne Elementtyp" <<<"$out"; then ok "f64-Argument an array ohne Elementtyp: laut abgewiesen"
else no "f64-Argument an array ohne Elementtyp (rc=$rc)"; fi

printf 'unit main;\nfn zeige(a: array<pchar>) { PrintLn(a[1]); }\nfn main(): int64 { var s := ["ab", "cd"]; zeige(s); return 0; }\n' > "$TMP/typed.lyx"
if out="$(bau "$TMP/typed.lyx" "$TMP/typed.bin")" && [ "$("$TMP/typed.bin")" = "cd" ]; then ok "array<pchar> nimmt Zeichenketten"
else no "array<pchar> nimmt Zeichenketten"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
