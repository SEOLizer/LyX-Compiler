#!/usr/bin/env bash
# tests/speicherregionen_abschnitt_4021_test.sh -- #4021: --emit=obj (arm64, x86-64) legt je Region den
# Abschnitt `.lyx.region.NAME` an. Gemessen an der Wirkung: mit ld an eine Adresse gebunden,
# unter qemu liest das Programm seine Variablen dort.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LD="$(command -v aarch64-linux-gnu-ld || true)"; AS="$(command -v aarch64-linux-gnu-as || true)"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

printf 'region FAST size=64\nregion SLOW size=64\n' > "$TMP/p.txt"
cat > "$TMP/o.lyx" <<'LYX'
var d: int64 := 3;
var a: int64 region FAST := 11;
var s: int64 region SLOW := 20;
var b: [2]int64 region FAST;
fn main(): int64 {
  b[1] := 8;
  if (@a != 0x20000000) { return 1; }
  if (peek64(0x20000000) != 11 || peek64(0x30000000) != 20) { return 2; }
  return a + s + b[1] + d;
}
LYX
printf '.global _go\n_go:\n  bl main\n  mov x8, #93\n  svc #0\n' > "$TMP/s.s"
if [ -z "$LD" ] || [ -z "$AS" ] || [ -z "${QEMU_ARM64:-}" ]; then echo "SKIP arm64: Binutils oder qemu fehlen"
elif "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=arm64 --emit=obj "$TMP/o.lyx" -o "$TMP/o.o" >"$TMP/cc" 2>&1 \
   && "$AS" "$TMP/s.s" -o "$TMP/s.o" \
   && "$LD" -e _go --section-start=.lyx.region.FAST=0x20000000 --section-start=.lyx.region.SLOW=0x30000000 "$TMP/s.o" "$TMP/o.o" -o "$TMP/o.bin" 2>>"$TMP/cc"; then
  "$QEMU_ARM64" "$TMP/o.bin"; rc=$?
  [ $rc = 42 ] && ok arm64-abschnitte || no arm64-abschnitte "rc=$rc soll 42"
else no arm64-abschnitte "$(grep -i error "$TMP/cc" | head -3)"; fi

# x86-64: dazu Arrays und Structs (deren Zellen tragen absolute Zeiger in die Region).
cat > "$TMP/x.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var d: int64 := 3;
var a: int64 region FAST := 11;
var s: int64 region SLOW := 20;
var arr: [3]int64 region FAST;
var q: P region SLOW;
var ga: [2]int64;
fn in_(p: int64, b: int64): bool { return p >= b && p < b + 64; }
fn main(): int64 {
  arr[2] := 8; q.y := 4; ga[1] := 1;
  if (@a != 0x20000000) { return 1; }
  if (peek64(0x20000000) != 11 || peek64(0x30000000) != 20) { return 2; }
  if (!in_(@arr[2], 0x20000000) || peek64(@arr[2]) != 8) { return 3; }
  var p: int64 := q as int64;
  if (!in_(p, 0x30000000) || peek64(p + 8) != 4) { return 4; }
  if (in_(@ga[1], 0x20000000) || in_(@ga[1], 0x30000000)) { return 5; }
  return a + s + arr[2] + d;
}
LYX
for o in -O0 -O2; do
  if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --emit=obj $o "$TMP/x.lyx" -o "$TMP/x.o" >"$TMP/cc" 2>&1 \
     && ld --section-start=.lyx.region.FAST=0x20000000 --section-start=.lyx.region.SLOW=0x30000000 "$TMP/x.o" -o "$TMP/x.bin" 2>>"$TMP/cc"; then
    "$TMP/x.bin"; rc=$?
    [ $rc = 42 ] && ok "x86-abschnitte$o" || no "x86-abschnitte$o" "rc=$rc soll 42"
  else no "x86-abschnitte$o" "$(grep -i 'error\|ld:' "$TMP/cc" | head -3)"; fi
done

# Zwei Objekte mit derselben Region lassen sich binden: die Regionssymbole sind lokal.
printf 'var t: int64 region FAST := 20;\nfn bwert(): int64 { return t; }\nfn main(): int64 { return 0; }\n' > "$TMP/b.lyx"
printf '@capabilities([system.unsafe.ffi])\nextern fn bwert(): int64 link "b";\nvar a: int64 region FAST := 22;\nfn main(): int64 { return a + bwert(); }\n' > "$TMP/a.lyx"
if "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --emit=obj "$TMP/a.lyx" -o "$TMP/a.o" >"$TMP/cc" 2>&1 \
   && "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --emit=obj "$TMP/b.lyx" -o "$TMP/b.o" >>"$TMP/cc" 2>&1 \
   && objcopy --localize-symbol=_start --localize-symbol=main "$TMP/b.o" 2>>"$TMP/cc" \
   && ld "$TMP/a.o" "$TMP/b.o" -o "$TMP/ab.bin" 2>>"$TMP/cc"; then
  "$TMP/ab.bin"; rc=$?
  [ $rc = 42 ] && ok x86-zwei-objekte || no x86-zwei-objekte "rc=$rc soll 42"
else no x86-zwei-objekte "$(grep -i 'error\|ld:\|multiple' "$TMP/cc" | head -3)"; fi
if [ -n "$LD" ] && "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=arm64 --emit=obj "$TMP/a.lyx" -o "$TMP/a64.o" >"$TMP/cc" 2>&1 \
   && "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" --target=arm64 --emit=obj "$TMP/b.lyx" -o "$TMP/b64.o" >>"$TMP/cc" 2>&1 \
   && aarch64-linux-gnu-objcopy --localize-symbol=_start --localize-symbol=main "$TMP/b64.o"; then
  "$LD" -r "$TMP/a64.o" "$TMP/b64.o" -o "$TMP/ab64.o" 2>"$TMP/cc" && ok arm64-zwei-objekte || no arm64-zwei-objekte "$(head -3 "$TMP/cc")"
elif [ -n "$LD" ]; then no arm64-zwei-objekte "$(grep -i error "$TMP/cc" | head -3)"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
