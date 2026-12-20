#!/usr/bin/env bash
# tests/indexed_call_import_3632_test.sh — #3632: `tab[i](args)` auf ein Array aus einer
# importierten Unit. Der Elementtyp war in sema unbestimmt, der Aufruf ging durch und
# fuehrte beim Lauf zum Speicherzugriffsfehler (rc 139). Jetzt bricht sema laut ab, wie
# bei einem lokalen Array (#3570). Gegenprobe: ein lokales Array gleicher Art meldet
# dieselbe Abweisung; ein importiertes Array mit Funktionstyp-Elementen bleibt erlaubt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$TMP" && "$LYXC" --std-path="$TMP" "$1" -o "$2") >"$TMP/log" 2>&1; echo $?; }
printf 'unit a;\npub var tab: int64[3];\n' > "$TMP/a.lyx"
printf 'unit main;\nimport a;\nfn main(): int64 { tab[1] := 5; var r: int64 := tab[1](2); PrintLn(r); return 0; }\n' > "$TMP/m1.lyx"
rc=$(bau m1.lyx m1.bin)
if [ "$rc" != 0 ] && grep -q "kein Funktionszeiger" "$TMP/log" && [ ! -e "$TMP/m1.bin" ]; then ok "importiertes int-Array, Aufruf tab[1](2): laut abgewiesen"
else no "importiertes int-Array, Aufruf (rc=$rc)"; fi

printf 'unit main;\nfn main(): int64 { var tab: int64[3]; tab[1] := 5; var r: int64 := tab[1](2); PrintLn(r); return 0; }\n' > "$TMP/m2.lyx"
rc=$(bau m2.lyx m2.bin)
if [ "$rc" != 0 ] && grep -q "kein Funktionszeiger" "$TMP/log"; then ok "lokales int-Array, gleicher Aufruf: laut abgewiesen (Gegenprobe)"
else no "lokales int-Array (rc=$rc)"; fi

printf 'unit b;\npub type F = fn(int64): int64;\npub var fs: F[2];\n' > "$TMP/b.lyx"
printf 'unit main;\nimport b;\nfn tw(x: int64): int64 { return x * 2; }\nfn main(): int64 { fs[0] := tw; PrintLn(fs[0](21)); return 0; }\n' > "$TMP/m3.lyx"
rc=$(bau m3.lyx m3.bin)
if [ "$rc" = 0 ] && [ "$("$TMP/m3.bin")" = "42" ]; then ok "importiertes Array von fn-Typ: Aufruf druckt 42"
else no "importiertes fn-Typ-Array (rc=$rc): $(tr '\n' ' ' < "$TMP/log")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
