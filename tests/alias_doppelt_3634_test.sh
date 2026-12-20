#!/usr/bin/env bash
# tests/alias_doppelt_3634_test.sh — #3634: zwei Imports mit demselben Alias auf
# VERSCHIEDENE Units derselben Datei. Vorher gewann der erste still (k.F() ging an a,
# obwohl b gemeint war). Jetzt laut abgewiesen. Gegenprobe: derselbe Alias in zwei
# verschiedenen Dateien mit gleichnamigen Funktionen wird laut abgewiesen (Codegen:
# gleiche Marke k_F aus zwei Units); mit verschiedenen Funktionsnamen laeuft es.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
printf 'unit a;\npub fn F(): int64 { return 1; }\n' > "$TMP/a.lyx"
printf 'unit b;\npub fn F(): int64 { return 2; }\n' > "$TMP/b.lyx"
printf 'unit c;\nimport a as k;\nimport b as k;\npub fn G(): int64 { return k.F(); }\n' > "$TMP/c.lyx"
printf 'unit main;\nimport c;\nfn main(): int64 { PrintLn(c.G()); return 0; }\n' > "$TMP/m1.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m1.lyx -o m1.bin) >"$TMP/log1" 2>&1; rc=$?
if [ "$rc" != 0 ] && grep -q "doppelt belegt" "$TMP/log1"; then ok "zwei Imports mit Alias k auf a und b: laut abgewiesen"
else no "doppelter Alias nicht abgewiesen (rc=$rc)"; fi

printf 'unit main;\nimport a as k;\nimport b as m;\nfn main(): int64 { PrintLn(k.F()); PrintLn(m.F()); return 0; }\n' > "$TMP/m2.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m2.lyx -o m2.bin) >"$TMP/log2" 2>&1; rc2=$?
if [ "$rc2" = 0 ] && [ "$("$TMP/m2.bin" | tr '\n' ' ')" = "1 2 " ]; then ok "verschiedene Aliase k und m: druckt 1 und 2"
else no "verschiedene Aliase (rc=$rc2)"; fi

printf 'unit c2;\nimport a as k;\npub fn H(): int64 { return k.F(); }\n' > "$TMP/c2.lyx"
printf 'unit d;\nimport b as k;\npub fn J(): int64 { return k.F(); }\n' > "$TMP/d.lyx"
printf 'unit main;\nimport c2;\nimport d;\nfn main(): int64 { PrintLn(H()); PrintLn(J()); return 0; }\n' > "$TMP/m3.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m3.lyx -o m3.bin) >"$TMP/log3" 2>&1; rc3=$?
if [ "$rc3" != 0 ] && grep -q "demselben Alias aus zwei Units" "$TMP/log3" && [ ! -e "$TMP/m3.bin" ]; then ok "gleicher Alias k in zwei Dateien, gleichnamige Funktion F: laut abgewiesen"
else no "gleicher Alias k, gleichnamige Funktion (rc=$rc3): $(tr '\n' ' ' < "$TMP/log3")"; fi

printf 'unit e;\npub fn G(): int64 { return 3; }\n' > "$TMP/e.lyx"
printf 'unit c3;\nimport a as k;\npub fn H(): int64 { return k.F(); }\n' > "$TMP/c3.lyx"
printf 'unit d3;\nimport e as k;\npub fn J(): int64 { return k.G(); }\n' > "$TMP/d3.lyx"
printf 'unit main;\nimport c3;\nimport d3;\nfn main(): int64 { PrintLn(H()); PrintLn(J()); return 0; }\n' > "$TMP/m4.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m4.lyx -o m4.bin) >"$TMP/log4" 2>&1; rc4=$?
if [ "$rc4" = 0 ] && [ "$("$TMP/m4.bin" | tr '\n' ' ')" = "1 3 " ]; then ok "gleicher Alias k, verschiedene Funktionsnamen: druckt 1 und 3"
else no "gleicher Alias k, verschiedene Namen (rc=$rc4)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
