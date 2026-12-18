#!/usr/bin/env bash
# tests/mcdc_ziele_3486_test.sh -- --mcdc-laufzeit auf arm64/riscv64 und mehr als 8 Bedingungen (#3486).
# Gemessen wird der Bericht aus den .mcdc-Dateien echter Laeufe (arm64/riscv64 unter qemu), dazu die
# Zaehler McdcAuswertungen/McdcWahr, die Ausstiege (return aus main, exit in Unterfunktion, panic) und
# beide Seiten: ohne den vierten Lauf ist die eine Bedingung NICHT abgedeckt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

ZIELE="linux"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv64"

cat > p.lyx <<'LYX'
fn main(): int64 {
  var m: int64 := GetArgC() - 1;
  var r: int64 := 0;
  if ((((m >> 2) & 1) != 0 && ((m >> 1) & 1) != 0) || (m & 1) != 0) { r := 1; }
  return r;
}
LYX
# 10 Bedingungen: Zeilenliste statt Bitmap. m = Zahl der Argumente, je Lauf hoechstens ein Bit.
cat > g.lyx <<'LYX'
fn main(): int64 {
  var m: int64 := GetArgC() - 1;
  var r: int64 := 0;
  if ((m&1)!=0 || (m&2)!=0 || (m&4)!=0 || (m&8)!=0 || (m&16)!=0 || (m&32)!=0 || (m&64)!=0 || (m&128)!=0 || (m&256)!=0 || (m&512)!=0) { r := 1; }
  return r;
}
LYX
# 512 verschiedene Zeilen: die Liste (256) laeuft voll, der Bericht sagt es.
{ printf 'fn main(): int64 {\n  var i: int64 := 0;\n  while (i < 600) {\n    if (((i&1)!=0 || i>=0)'
  for b in 2 4 8 16 32 64 128 256; do printf ' && ((i&%d)!=0 || i>=0)' "$b"; done
  printf ') { }\n    i := i + 1;\n  }\n  return 0;\n}\n'; } > v.lyx
cat > z.lyx <<'LYX'
fn raus(k: int64) {
  if (k > 1) { exit(McdcAuswertungen(0) * 10 + McdcWahr(0)); }
}
fn main(): int64 {
  var k: int64 := 0;
  while (k < 5) { raus(k); k := k + 1; }
  return 0;
}
LYX
cat > a.lyx <<'LYX'
fn main(): int64 {
  var k: int64 := GetArgC();
  if (k > 0) { panic("aus"); }
  return 0;
}
LYX

for t in $ZIELE; do
  Q=""; [ "$t" = arm64 ] && Q=$QEMU_ARM64; [ "$t" = riscv64 ] && Q=$QEMU_RISCV64
  bau() { "$LYXC" --std-path="$ROOT" --target="$t" --mcdc-laufzeit "$1.lyx" -o "$1.$t" >"$1.$t.log" 2>&1 || { no "$t-$1-bau" "$(grep -i error "$1.$t.log" | head -1)"; return 1; }; }
  lauf() { local p="$1" m="$2" a=() k=0; while [ "$k" -lt "$m" ]; do a+=(x); k=$((k+1)); done
    rm -f "$p.$t.mcdc"; $Q "./$p.$t" "${a[@]}" >/dev/null 2>&1; local rc=$?; [ -f "$p.$t.mcdc" ] && cp "$p.$t.mcdc" "$p.$t.$m.run"; return $rc; }
  bericht() { local n="$1"; shift; rm -f "$n.txt"; "$LYXC" --mcdc-bericht="$n.txt" "$@" >"$n.out" 2>&1; }

  if bau p; then
    for m in 0 1 4 6; do lauf p $m; done
    bericht "$t-alle" p.$t.{0,1,4,6}.run
    [ "$(grep -c ': abgedeckt' "$t-alle.txt" 2>/dev/null)" = 3 ] && ok "$t-paare-alle" || no "$t-paare-alle" "$(head -5 "$t-alle.txt" 2>/dev/null)"
    bericht "$t-drei" p.$t.{0,1,6}.run
    grep -q 'Bedingung 1: NICHT abgedeckt' "$t-drei.txt" 2>/dev/null && ok "$t-paare-luecke" || no "$t-paare-luecke" "$(head -5 "$t-drei.txt" 2>/dev/null)"
  fi
  if bau g; then
    for m in 0 1 2 4 8 16 32 64 128 256 512; do lauf g $m; done
    bericht "$t-g" g.$t.{0,1,2,4,8,16,32,64,128,256,512}.run
    [ "$(grep -c ': abgedeckt' "$t-g.txt" 2>/dev/null)" = 10 ] && ok "$t-zehn-alle" || no "$t-zehn-alle" "$(head -3 "$t-g.txt" 2>/dev/null)"
    bericht "$t-g9" g.$t.{0,1,2,4,8,16,32,64,128,256}.run
    grep -q 'Bedingung 9: NICHT abgedeckt' "$t-g9.txt" 2>/dev/null && [ "$(grep -c ': abgedeckt' "$t-g9.txt")" = 9 ] && ok "$t-zehn-luecke" || no "$t-zehn-luecke" "$(grep -c ': abgedeckt' "$t-g9.txt" 2>/dev/null)"
  fi
  if bau v; then
    lauf v 0; bericht "$t-v" v.$t.0.run
    grep -q '256 verschiedene Zeilen' "$t-v.txt" 2>/dev/null && grep -q 'Zeilenliste voll' "$t-v.txt" && ok "$t-liste-voll" || no "$t-liste-voll" "$(head -3 "$t-v.txt" 2>/dev/null)"
  fi
  if bau z; then
    lauf z 0; rc=$?
    # k=0,1 falsch, k=2 wahr -> 3 Auswertungen, 1 wahr; exit in der Unterfunktion schreibt die Datei
    [ $rc = 31 ] && [ -s "z.$t.mcdc" ] && ok "$t-zaehler-und-exit-dump" || no "$t-zaehler-und-exit-dump" "rc=$rc"
  fi
  if bau a; then
    lauf a 0; rc=$?
    [ $rc != 0 ] && [ -s "a.$t.mcdc" ] && ok "$t-panic-dump" || no "$t-panic-dump" "rc=$rc"
  fi
done

# Ziele ohne Datei-Laufzeit bleiben laut abgewiesen
for t in lyxos arm-cm4; do
  if "$LYXC" --std-path="$ROOT" --target="$t" --mcdc-laufzeit p.lyx -o x.bin >x.log 2>&1; then no "$t-laut" "ohne Fehler"
  elif grep -q 'mcdc-laufzeit ist nur' x.log; then ok "$t-laut"; else no "$t-laut" "$(head -c 160 x.log)"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
