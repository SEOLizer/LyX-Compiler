#!/usr/bin/env bash
# tests/pc_matrix_3745_test.sh -- #3745: jedes Ziel ohne Pruefung scheitert
# einzeln; kein Ziel und kein Format laesst einen Vertrag still fallen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
printf '@performance(max_code_size: 500)\nfn f(a: int64): int64 { return a + 1; }\nfn main(): int64 { return f(0) - 1; }\n' > p.lyx

# arm64/riscv64 pruefen Code/Stapel: tests/pc_fremd_3745_test.sh
for z in i386 arm32 win64 windows-arm64 macos-x86_64 macos-arm64 android-arm64 arm-cm4 esp32 wasm32 lyxos lyxos-kernel; do
  rm -f x; timeout 120 "$LYXC" --std-path="$ROOT" p.lyx -o x --target=$z > log 2>&1; rc=$?
  [ $rc != 0 ] && [ ! -e x ] && grep -q 'LYX-PERF-001' log && ok || no "$z" "rc=$rc $(grep -m1 -E 'LYX|rror' log)"
done
for a in --format=pe --format=macho; do
  rm -f x; timeout 120 "$LYXC" --std-path="$ROOT" p.lyx -o x $a > log 2>&1; [ $? != 0 ] && [ ! -e x ] && ok || no "$a" "Image ohne Pruefung"
done

bash "$ROOT/tools/perf_matrix.sh" "$LYXC" p.lyx m x86_64 wasm32 -- --std-path="$ROOT" > log 2>&1
[ $? = 1 ] && grep -q '^x86_64: PASS' log && grep -q '^wasm32: FAIL' log && grep -q 'Matrix: gesperrt' log && [ -f m/x86_64.bin ] && [ -f m/x86_64.json ] && [ ! -f m/wasm32.bin ] && ok || no "Matrix gesperrt" "$(cat log)"
bash "$ROOT/tools/perf_matrix.sh" "$LYXC" p.lyx m x86_64 -- --std-path="$ROOT" > log 2>&1 && grep -q 'Matrix: PASS' log && ok || no "Matrix PASS" "$(cat log)"

# Verbraucher prueft nach dem Linken: die Unit zaehlt im Budget mit
printf 'unit gross;\npub fn g(data: int64): int64 { var s: int64 := 0; for i := 0 to 31 do { s := s ^ peek64(data + i * 8); } return s; }\n' > gross.lyx
printf 'import gross;\n@performance(max_code_size: 100)\nfn f(a: int64): int64 { return g(a); }\nfn main(): int64 { return 0; }\n' > u.lyx
rm -f x; timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP" u.lyx -o x > log 2>&1; [ $? != 0 ] && grep -q 'LYX-PERF-002' log && ok || no "Unit zaehlt" "$(grep -m2 error log)"
# eine .lyu ohne Quelle bringt keinen Code mit: kein Image ohne Nachweis
mkdir lib; timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit gross.lyx -o lib/gross.lyu > log 2>&1; mv gross.lyx gross.weg
rm -f x; timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP/lib" u.lyx -o x > log 2>&1; [ $? != 0 ] && [ ! -e x ] && ok || no "lyu" "Image ohne Code der Unit"

# die .lyu traegt den Vertrag; der Verbraucher hat ohne Quelle keinen Nachweis
printf 'unit vlib;\n@no_heap @performance(max_stack: 256, scope: "local")\npub fn g(x: int64): int64 { return x + 1; }\n' > vlib.lyx
printf 'import vlib;\nfn main(): int64 { return g(0) - 1; }\n' > v.lyx
mkdir ohne mit
for a in "ohne" "mit --with-objcode"; do
  set -- $a; d=$1; shift
  timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit "$@" vlib.lyx -o $d/vlib.lyu > log 2>&1 && [ -f $d/vlib.lyu ] && ok || no "lyu-Vertrag $d" "$(grep -m2 error log)"
done
mv vlib.lyx vlib.weg
for d in ohne mit; do
  for z in x86_64 arm64; do
    timeout 120 "$LYXC" --std-path="$ROOT" --target=$z -I "$TMP/$d" v.lyx -o v_${d}_$z > log 2>&1
    [ $? != 0 ] && [ ! -e v_${d}_$z ] && grep -q 'LYX-PERF-003: Vertrag aus .lyu' log && ok || no "Verbraucher $d $z" "$(grep -m2 -E 'LYX|rror' log)"
  done
done

# alle Schluessel ueberleben die .lyu: der Verbraucher sieht immer PERF-003,
# nie einen Folgefehler ueber einen verlorenen Schluessel
i=0
for a in 'target_cycles: 100, evidence: "measured"' 'max_stack: 256, variant: "unroll2"' 'max_stack: 256, prefer: ["code_size", "stack"]'; do
  i=$((i+1)); mkdir k$i
  printf 'unit klib;\n@performance(%s)\npub fn g(x: int64): int64 { var s: int64 := 0; for j := 0 to 7 do { s := s ^ x; } return s; }\n' "$a" > klib.lyx
  printf 'import klib;\nfn main(): int64 { return g(0); }\n' > k.lyx
  timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit klib.lyx -o k$i/klib.lyu > log 2>&1; mv klib.lyx klib_$i.weg
  timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP/k$i" k.lyx -o k$i/x > log 2>&1
  [ $? != 0 ] && grep -q 'LYX-PERF-003: Vertrag aus .lyu' log && ok || no "lyu Schluessel $a" "$(grep -m2 -E 'LYX|rror' log)"
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
