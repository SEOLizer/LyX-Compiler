#!/usr/bin/env bash
# tests/vorlage_privat_rumpf_test.sh — ein Name im Rumpf einer Vorlage (<T>), der in der
# Unit nur PRIVAT existiert, wird nie still gebunden. Gepinnt werden drei Wege, auf denen
# ein privater Name erreichbar sein koennte: (A) Vorlage in der Wurzel, (B) gepunkteter
# Unit-Name, (C) Vorlage in einer importierten Quell-Unit, die den privaten Namen einer
# dritten Unit nimmt. Jeder Fall muss rc != 0 liefern und darf kein Programm erzeugen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
mkdir -p "$TMP/src/a" "$TMP/lyu"
printf 'unit pk;\nfn geheim(): int64 { return 5; }\npub fn oeffentlich(): int64 { return geheim(); }\n' > "$TMP/src/pk.lyx"
printf 'unit a.pk;\nfn geheim(): int64 { return 5; }\npub fn oeffentlich(): int64 { return geheim(); }\n' > "$TMP/src/a/pk.lyx"
printf 'unit lib;\nimport pk;\npub fn w<T>(a: T): int64 { return geheim(); }\n' > "$TMP/src/lib.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP/src" --compile-unit --with-objcode "$TMP/src/pk.lyx" -o "$TMP/lyu/pk.lyu") >"$TMP/cu.log" 2>&1 || { echo "FAIL .lyu-Bau"; exit 1; }

# (A) Vorlage einer Klasse in der Wurzel ruft privaten Namen der .lyu.
printf 'unit main;\nimport pk;\ntype Box<T> = class {\n  v: T;\n  fn M(): int64 { return geheim(); }\n}\nfn main(): int64 { var b: Box<int64> := Box<int64>(); PrintLn(b.M()); return 0; }\n' > "$TMP/src/a_main.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP/src" -I"$TMP/lyu" "$TMP/src/a_main.lyx" -o "$TMP/a.bin") >"$TMP/la" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ ! -e "$TMP/a.bin" ] && grep -q "nicht pub" "$TMP/la"; then ok "(A) Klassen-Vorlage, privater Name: laut abgewiesen"
else no "(A) Klassen-Vorlage, privater Name (rc=$rc)"; fi

# (B) gepunkteter Unit-Name, privater Name, Vorlage in der Wurzel.
printf 'unit main;\nimport a.pk;\nfn w<T>(a: T): int64 { return geheim(); }\nfn main(): int64 { PrintLn(w<int64>(1)); return 0; }\n' > "$TMP/src/b_main.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP/src" "$TMP/src/b_main.lyx" -o "$TMP/b.bin") >"$TMP/lb" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ ! -e "$TMP/b.bin" ] && grep -q "nicht pub" "$TMP/lb"; then ok "(B) gepunkteter Unit-Name, privater Name: laut abgewiesen"
else no "(B) gepunkteter Unit-Name (rc=$rc)"; fi

# (C) Vorlage in importierter Quell-Unit, privater Name aus der Unit pk.
printf 'unit main;\nimport lib;\nfn main(): int64 { PrintLn(w<int64>(1)); return 0; }\n' > "$TMP/src/c_main.lyx"
(cd "$TMP" && "$LYXC" --std-path="$TMP/src" -I"$TMP/lyu" "$TMP/src/c_main.lyx" -o "$TMP/c.bin") >"$TMP/lc" 2>&1; rc=$?
if [ "$rc" != 0 ] && [ ! -e "$TMP/c.bin" ] && grep -q "geheim" "$TMP/lc"; then ok "(C) Vorlage in importierter Unit, privater Name: laut abgewiesen"
else no "(C) Vorlage in importierter Unit (rc=$rc)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
