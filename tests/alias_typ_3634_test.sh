#!/usr/bin/env bash
# tests/alias_typ_3634_test.sh — #3634 (a): `alias.T` als Typname in Typposition.
# Vorher Parse-Fehler (`var t: k.T`). Jetzt: k.T und k.S binden an die Unit des
# Alias und laufen mit dem richtigen Wert. Gleichnamige Typen zweier Units werden
# laut abgewiesen (der Codegen bindet nach dem Namen, nie still an die erste Unit).
# Ohne Alias (`a.S` bei `import a;`) und unbekannter Typname: laut abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

printf 'unit a;\npub type T = int64;\npub type S = struct {\n  x: int64;\n};\n' > "$TMP/a.lyx"
printf 'unit b;\npub type S = struct {\n  y: int64;\n  z: int64;\n};\n' > "$TMP/b.lyx"

printf 'import a as k;\nfn main(): int64 { var t: k.T := 5; PrintLn(t); return 0; }\n' > "$TMP/m1.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m1.lyx -o m1.bin) >"$TMP/log1" 2>&1; rc1=$?
if [ "$rc1" = 0 ] && [ "$("$TMP/m1.bin" | tr -d '\n')" = "5" ]; then ok "var t: k.T druckt 5"
else no "var t: k.T (rc=$rc1): $(tr '\n' ' ' < "$TMP/log1")"; fi

printf 'import a as k;\nfn main(): int64 { var s: k.S; s.x := 7; PrintLn(s.x); return 0; }\n' > "$TMP/m2.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m2.lyx -o m2.bin) >"$TMP/log2" 2>&1; rc2=$?
if [ "$rc2" = 0 ] && [ "$("$TMP/m2.bin" | tr -d '\n')" = "7" ]; then ok "var s: k.S mit Feld x druckt 7"
else no "var s: k.S (rc=$rc2): $(tr '\n' ' ' < "$TMP/log2")"; fi

printf 'import a as k;\nimport b as m;\nfn main(): int64 { var s: k.S; var u: m.S; PrintLn(s.x); PrintLn(u.y); return 0; }\n' > "$TMP/m3.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m3.lyx -o m3.bin) >"$TMP/log3" 2>&1; rc3=$?
if [ "$rc3" != 0 ] && grep -q "gleichnamiger Typ in zwei Units" "$TMP/log3" && [ ! -e "$TMP/m3.bin" ]; then ok "k.S und m.S gleichnamig in zwei Units: laut abgewiesen, kein Binary"
else no "gleichnamige Typen nicht laut abgewiesen (rc=$rc3): $(tr '\n' ' ' < "$TMP/log3")"; fi

printf 'import a;\nfn main(): int64 { var s: a.S; s.x := 7; PrintLn(s.x); return 0; }\n' > "$TMP/m4.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m4.lyx -o m4.bin) >"$TMP/log4" 2>&1; rc4=$?
if [ "$rc4" != 0 ] && grep -q "kein Modulalias" "$TMP/log4" && [ ! -e "$TMP/m4.bin" ]; then ok "a.S ohne Alias: laut abgewiesen"
else no "a.S ohne Alias nicht laut abgewiesen (rc=$rc4)"; fi

printf 'import a as k;\nfn main(): int64 { var s: k.Q; return 0; }\n' > "$TMP/m5.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP" m5.lyx -o m5.bin) >"$TMP/log5" 2>&1; rc5=$?
if [ "$rc5" != 0 ] && grep -q "unter dem Modulalias" "$TMP/log5" && [ ! -e "$TMP/m5.bin" ]; then ok "k.Q unbekannt: laut abgewiesen"
else no "k.Q nicht laut abgewiesen (rc=$rc5)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
