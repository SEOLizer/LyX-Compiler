#!/usr/bin/env bash
# tests/alias_rueckgabetyp_3642_test.sh — #3642: Rueckgabetyp eines alias.F()-Aufrufs.
# Zwei Units exportieren je `pub fn F()` mit verschiedenem Rueckgabetyp (f64 in a,
# int64 in b). sema: `var s: int64 := x.F()` (x = a) ist eine Typverletzung und wird
# laut abgewiesen; vorher still angenommen. Gegenprobe: `var f: f64 := x.F()` druckt 1.500000.
# x86-Druckpfad: PrintLn(y.F()) druckt den int64-Wert 7 (vorher 0.000000, weil der
# Rueckgabetyp des gleichnamigen a.F gewann); var g: int64 := y.F() rechnet mit 7.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
printf 'unit a;\npub fn F(): f64 { return 1.5; }\n' > "$TMP/a.lyx"
printf 'unit b;\npub fn F(): int64 { return 7; }\n' > "$TMP/b.lyx"
bau() { (cd "$TMP" && "$LYXC" --std-path="$TMP" "$1" -o "$2") >"$TMP/log" 2>&1; echo $?; }

printf 'unit main;\nimport a as x;\nimport b as y;\nfn main(): int64 { var s: int64 := x.F(); PrintLn(s); return 0; }\n' > "$TMP/m1.lyx"
rc=$(bau m1.lyx m1.bin)
if [ "$rc" != 0 ] && grep -qi "f64\|typ" "$TMP/log"; then ok "var s: int64 := x.F() (f64): laut abgewiesen"
else no "var s: int64 := x.F() (f64) nicht abgewiesen (rc=$rc)"; fi

printf 'unit main;\nimport a as x;\nimport b as y;\nfn main(): int64 { PrintLn(y.F()); return 0; }\n' > "$TMP/m4.lyx"
rc=$(bau m4.lyx m4.bin)
if [ "$rc" = 0 ] && [ "$("$TMP/m4.bin")" = "7" ]; then ok "PrintLn(y.F()) (int64, gleichnamig zu a.F f64): druckt 7"
else no "PrintLn(y.F()) (rc=$rc): $("$TMP/m4.bin" 2>&1 | tr '\n' ' ')"; fi

printf 'unit main;\nimport a as x;\nimport b as y;\nfn main(): int64 { var g: int64 := y.F(); PrintLn(g + 1); return 0; }\n' > "$TMP/m5.lyx"
rc=$(bau m5.lyx m5.bin)
if [ "$rc" = 0 ] && [ "$("$TMP/m5.bin")" = "8" ]; then ok "var g: int64 := y.F(); g + 1: druckt 8"
else no "var g: int64 := y.F() (rc=$rc)"; fi

printf 'unit main;\nimport a as x;\nimport b as y;\nfn main(): int64 { var f: f64 := x.F(); PrintLn(f); return 0; }\n' > "$TMP/m3.lyx"
rc=$(bau m3.lyx m3.bin)
if [ "$rc" = 0 ] && [ "$("$TMP/m3.bin")" = "1.500000" ]; then ok "var f: f64 := x.F(): druckt 1.500000"
else no "var f: f64 := x.F() (rc=$rc)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
