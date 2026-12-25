#!/usr/bin/env bash
# tests/tmr_sweep_ziele_3487_test.sh -- --tmr-sweep=schleife auf arm64/riscv64 (#3487), unter qemu.
# Wie tests/tmr_sweep_lokal_3288_test.sh: eine Kopie wird verfaelscht (auf den IR-Zielen liegt B bei
# @k - 8), eine Schleife laeuft, die Kopie wird DIREKT gelesen. Gegenseiten: ohne Schalter bleibt sie
# verfaelscht, unter der Periode auch; eine Variable eines beendeten Blocks stoert den Sweep nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { # ZIEL QEMU NAME SCHALTER QUELLE ERWARTET
  printf '%s\n' "$5" > "$TMP/c.lyx"
  # shellcheck disable=SC2086
  if ! "$LYXC" --std-path="$ROOT" --target="$1" $4 "$TMP/c.lyx" -o "$TMP/c.bin" >"$TMP/c.err" 2>&1; then no "$1-$3" "$(grep -h error "$TMP/c.err" | head -1)"; return; fi
  got="$("$2" "$TMP/c.bin" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$6 " ]; then ok "$1-$3"; else no "$1-$3" "got='$got' want='$6'"; fi
}

Q='import src.std.io;
fn main(): int64 {
  @redundant var k: int64 := 11;
  var p: int64 := @k;
  poke64(p - 8, 5);
  var i: int64 := 0;
  while (i < 10) { i += 1; }
  PrintLn(peek64(p - 8));
  while (i < 5000) { i += 1; }
  PrintLn(peek64(p - 8));
  return 0;
}'
# alle Schleifenformen; Periode 7: die siebte Bedingungspruefung heilt
F='import src.std.io;
fn main(): int64 {
  @redundant var k: int64 := 11;
  var p: int64 := @k;
  poke64(p - 8, 5);
  for i := 1 to 20 do { }
  PrintLn(peek64(p - 8));
  poke64(p - 8, 5);
  for j in range(0, 20) { }
  PrintLn(peek64(p - 8));
  poke64(p - 8, 5);
  var n: int64 := 0;
  repeat { n += 1; } until (n >= 20);
  PrintLn(peek64(p - 8));
  return 0;
}'
B='import src.std.io;
fn main(): int64 {
  if (GetArgC() > 0) {
    @redundant var inner: int64 := 3;
    PrintLn(inner + 0);
  }
  var a: int64 := 1;
  var b: int64 := 2;
  var c: int64 := 3;
  var i: int64 := 0;
  while (i < 5000) { i += 1; }
  PrintLn(a + b * 10 + c * 100);
  return 0;
}'

GELAUFEN=0
for z in arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
  t="${z%:*}"; q="${z#*:}"
  command -v "$q" >/dev/null || continue
  GELAUFEN=1
  lauf "$t" "$q" geheilt "--tmr-sweep=schleife" "$Q" "5 11"
  lauf "$t" "$q" ohne-schalter "" "$Q" "5 5"
  lauf "$t" "$q" periode-zu-gross "--tmr-sweep=schleife --tmr-sweep-periode=100000" "$Q" "5 5"
  lauf "$t" "$q" schleifenformen "--tmr-sweep=schleife --tmr-sweep-periode=7" "$F" "11 11 11"
  lauf "$t" "$q" schleifenformen-ohne "" "$F" "5 5 5"
  lauf "$t" "$q" beendeter-block "--tmr-sweep=schleife --tmr-sweep-periode=1" "$B" "3 321"
done

# #4028: lyxos (lokaler LBF-Lader, nur Rueckgabewert) und wasm32 (node), dazu auf allen IR-Zielen
# @redundant-Modulvariablen in Regionen. Rueckgabe 10*unter der Periode + nach der Periode:
# 61 = erst verfaelscht (5), dann geheilt (11); 55 ohne Schalter.
L='fn main(): int64 {
  @redundant var k: int64 := 11;
  var p: int64 := @k;
  poke64(p - 8, 5);
  var i: int64 := 0;
  while (i < 10) { i += 1; }
  var a: int64 := peek64(p - 8);
  while (i < 5000) { i += 1; }
  return a * 10 + peek64(p - 8);
}'
R='@redundant var t: int64 region SRAM := 11;
fn main(): int64 {
  poke64(@t + 4096, 5);
  var i: int64 := 0;
  while (i < 10) { i += 1; }
  var a: int64 := peek64(@t + 4096);
  while (i < 5000) { i += 1; }
  return a * 10 + peek64(@t + 4096);
}'
printf 'region SRAM size=32768\n' > "$TMP/p.txt"
printf '%s\n' "$L" > "$TMP/l.lyx"; printf '%s\n' "$R" > "$TMP/r.lyx"
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/x.lbf"c); return 111; }\n' "$TMP" > "$TMP/lr.lyx"
( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/lr.lyx" -o "$TMP/lr" >"$TMP/lr.err" 2>&1 )
sed -n '/^cat > "\$TMP\/wirt.mjs"/,/^EOF/p' "$ROOT/tests/wasm32_2121_test.sh" | sed '1d;$d' > "$TMP/wirt.mjs"
NODE="$(command -v node || command -v nodejs)"
# ir NAME QUELLE ZIEL SCHALTER ERWARTET
ir() {
  if ! "$LYXC" --std-path="$ROOT" --target="$3" --speicherprofil="$TMP/p.txt" $4 "$TMP/$2.lyx" -o "$TMP/x.lbf" >"$TMP/x.log" 2>&1; then
    no "$1" "$(grep -h error "$TMP/x.log" | head -1)"; return; fi
  case $3 in
    lyxos) ( ulimit -c 0; timeout 20 "$TMP/lr" >/dev/null 2>&1 ) 2>/dev/null; rc=$? ;;
    wasm32) "$NODE" "$TMP/wirt.mjs" "$TMP/x.lbf" main >/dev/null 2>&1; rc=$? ;;
    linux-arm64) "${QEMU_ARM64:-false}" "$TMP/x.lbf"; rc=$? ;;
    linux-riscv64) "${QEMU_RISCV64:-false}" "$TMP/x.lbf"; rc=$? ;;
  esac
  [ "$rc" = "$5" ] && ok "$1" || no "$1" "rc=$rc want $5"
}
for t in lyxos wasm32 linux-arm64 linux-riscv64; do
  [ $t = wasm32 ] && [ -z "$NODE" ] && { echo "SKIP wasm32"; continue; }
  [ $t = linux-arm64 ] && [ -z "$QEMU_ARM64" ] && continue
  [ $t = linux-riscv64 ] && [ -z "$QEMU_RISCV64" ] && continue
  ir "$t-region" r $t --tmr-sweep=schleife 61
  ir "$t-region-ohne" r $t "" 55
  # lyxos: Kopie B einer Lokalen bei @k - 8; wasm32: bei @k + 8 (Rahmen waechst dort aufwaerts).
  case $t in
    lyxos) ir "$t-lokal" l $t --tmr-sweep=schleife 61; ir "$t-lokal-ohne" l $t "" 55 ;;
    wasm32) sed 's/p - 8/p + 8/g' "$TMP/l.lyx" > "$TMP/lw.lyx"; ir "$t-lokal" lw $t --tmr-sweep=schleife 61; ir "$t-lokal-ohne" lw $t "" 55 ;;
  esac
done

# macos-arm64 hat kein @redundant: bleibt laut abgewiesen
for t in macos-arm64; do
  if "$LYXC" --std-path="$ROOT" --target="$t" --tmr-sweep=schleife "$TMP/c.lyx" -o "$TMP/x.bin" >"$TMP/x.log" 2>&1; then no "$t-laut" "ohne Fehler"
  elif grep -q 'tmr-sweep=schleife ist nur' "$TMP/x.log"; then ok "$t-laut"; else no "$t-laut" "$(head -c 160 "$TMP/x.log")"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
