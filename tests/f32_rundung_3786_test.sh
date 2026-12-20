#!/usr/bin/env bash
# tests/f32_rundung_3786_test.sh — #3786: `x as f32` rundet auf f32-Genauigkeit.
# Vorher blieb 16777217.0 als f32 16777217 (Zahl lief unveraendert als f64 weiter).
# Geprueft: Laufzeit (f64- und Ganzzahlquelle, Alias), Konstante,
# Modulvariable (x86-64, arm64, riscv64, wasm32); Gegenseite: `as f64` rundet NICHT.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/* 2>/dev/null; rmdir "$TMP" 2>/dev/null' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/r.lyx" <<'LYX'
unit main;
type Gl = f32;
con K: f64 := (16777217.0 as f32);
var G: f64 := (16777217 as f32);
fn id(x: f64): f64 { return x; }
fn p(v: f64) { PrintInt(v as int64); PrintStr(" "c); }
fn main(): int64 {
  var a: f64 := id(16777217.0);
  var b: f64 := id(16777219.0);
  var n: int64 := 16777217;
  p((a as f32) as f64); p(a as f32); p(b as f32); p(a as Gl); p(16777217.0 as f32);
  p(n as f32); p(K); p(G);
  p(id(0.1) as f32 * 1000000000.0);
  p(a as f64); p(n as f64);
  PrintStr("\n"c);
  return 0;
}
LYX
WANT="16777216 16777216 16777220 16777216 16777216 16777216 16777216 16777216 100000001 16777217 16777217 "

for z in x86_64 arm64 riscv64; do
  flag=""; emu=""
  [ $z = arm64 ] && { flag="--target=arm64"; emu="$QEMU_ARM64"; }
  [ $z = riscv64 ] && { flag="--target=riscv64"; emu="$QEMU_RISCV64"; }
  if ! ( cd "$ROOT" && "$LYXC" $flag "$TMP/r.lyx" --std-path="$ROOT" -o "$TMP/r.$z" ) >"$TMP/r.$z.log" 2>&1; then
    nok "$z uebersetzt nicht: $(grep -m1 -i error "$TMP/r.$z.log")"; continue; fi
  got="$($emu "$TMP/r.$z" 2>&1)"
  if [ "$got" = "$WANT" ]; then ok "$z"; else nok "$z: '$got' statt '$WANT'"; fi
done

NODE="$(command -v node || command -v nodejs)"
if [ -z "$NODE" ]; then nok "node fehlt -- wasm32 nicht gemessen"
elif ! ( cd "$ROOT" && "$LYXC" --target=wasm32 "$TMP/r.lyx" --std-path="$ROOT" -o "$TMP/r.wasm" ) >"$TMP/w.log" 2>&1; then
  nok "wasm32 uebersetzt nicht: $(grep -m1 -i error "$TMP/w.log")"
else
  cat > "$TMP/wirt.mjs" <<'JS'
import fs from 'fs';
let mem; const dec = new TextDecoder();
const env = { write:(fd,p,l)=>{process.stdout.write(dec.decode(new Uint8Array(mem.buffer,p,l)));}, random:(p,l)=>l, exit:(c)=>{process.exit(c);} };
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), {env});
mem = inst.exports.memory; inst.exports.main();
JS
  got="$("$NODE" "$TMP/wirt.mjs" "$TMP/r.wasm" 2>&1)"
  if [ "$got" = "$WANT" ]; then ok wasm32; else nok "wasm32: '$got' statt '$WANT'"; fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
