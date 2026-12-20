#!/usr/bin/env bash
# tests/konst_zyklus_import_3637_test.sh — #3637: zyklische Konstanten in einer
# IMPORTIERTEN Unit. Die Zyklusprüfung (#3537) lief nur am Wurzelmodul; ein
# Kreis `A := B + 1; B := A + 1` in ub.lyx ergab rc 0 und den Wert 6. Gemessen
# wird die Abweisung (rc != 0, Meldung) bzw. der Lauf. Gegenprobe: eine Unit mit
# einer nicht zyklischen Konstante laeuft und druckt ihren Wert.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

printf 'unit ub;\npub con A: int64 := B + 1;\npub con B: int64 := A + 1;\n' > "$TMP/ub.lyx"
printf 'unit main;\nimport ub;\nfn main(): int64 { PrintLn(A); return 0; }\n' > "$TMP/main.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" main.lyx -o main.bin) >"$TMP/log" 2>&1; rc=$?
if [ "$rc" != 0 ] && grep -q "zyklische Konstante" "$TMP/log"; then ok "Zyklus in importierter Unit: laut abgewiesen"
else no "Zyklus in importierter Unit: nicht abgewiesen (rc=$rc)"; fi

printf 'unit ub;\npub con C: int64 := 41 + 1;\n' > "$TMP/ub.lyx"
sed -i 's/PrintLn(A)/PrintLn(C)/' "$TMP/main.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" main.lyx -o main.bin) >"$TMP/log3" 2>&1; rc3=$?
if [ "$rc3" = 0 ] && [ "$("$TMP/main.bin")" = "42" ]; then ok "nicht zyklische Konstante aus importierter Unit: druckt 42"
else no "nicht zyklische Konstante (rc=$rc3)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
