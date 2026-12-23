#!/usr/bin/env bash
# tests/elementbreite_dicht_3811_test.sh -- #3811: schmale Arrays (int8/16/32, char, f32)
# liegen DICHT, auf allen Wegen gleich. Gemessen wird die Wirkung: Byte an p+16+i*w,
# Nachbarwerte und Werte nach push/pop/Literal/Feld/Ansicht; dieselbe erwartete
# Ausgabe auf jedem Ziel. Mit dem Stand davor (8 Byte je Element) rot.
# Die Ablehnungsseite steht in tests/elementbreite_3811_test.sh.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
NODE="$(command -v node || true)"
QEMU_I386="$(command -v qemu-i386 || true)"
QEMU_ARM="$(command -v qemu-arm || true)"

cat > "$TMP/wirt.mjs" <<'EOF'
import fs from 'fs';
const [file, fn, ...rest] = process.argv.slice(2);
const bytes = fs.readFileSync(file);
if (!WebAssembly.validate(bytes)) { console.error("VALIDATE-FEHLER"); process.exit(3); }
const mod = new WebAssembly.Module(bytes);
let mem;
const dec = new TextDecoder();
class ExitError extends Error { constructor(c) { super("exit"); this.code = c; } }
const env = {
  write: (fd, ptr, len) => {
    const s = dec.decode(new Uint8Array(mem.buffer, ptr, len));
    if (fd === 2) process.stderr.write(s); else process.stdout.write(s);
  },
  random: (ptr, len) => {
    globalThis.crypto.getRandomValues(new Uint8Array(mem.buffer, ptr, len));
    return len;
  },
  exit: (code) => { throw new ExitError(code); },
};
const inst = new WebAssembly.Instance(mod, { env });
mem = inst.exports.memory;
try {
  const r = inst.exports[fn](...rest.map(BigInt));
  if (process.env.WASM_ZEIGE_ERGEBNIS === "1") console.log("ERGEBNIS " + r);
  // Ein wasm-Modul hat keinen Exit-Code: `main` GIBT seinen Wert zurueck, und
  // was daraus wird, entscheidet der Wirt. Damit der Differenztest gegen das
  // native Erzeugnis dieselbe Groesse vergleicht, bildet dieser Wirt den
  // Rueckgabewert von main auf den Prozessstatus ab -- so wie es ein
  // Kommandozeilen-Wirt tun wuerde.
  if (fn === "main") process.exit(Number(BigInt(r) & 0xFFn));
} catch (e) {
  if (e instanceof ExitError) process.exit(e.code & 0xFF);
  throw e;
}
EOF

cat > "$TMP/il.lyx" <<'LYXEOF'
import src.std.io;
var g: int8[3];
type S = class { d: int16[]; };
fn w_(v: int64) { PrintInt(v); PrintStr(" "c); }
fn pk(p: int64, i: int64) { w_(peek8(p + 16 + i) & 255); }
fn take(x: int8[]) { x[1] := -100; }
fn f1() { var a: int8[4]; a[0] := 100; a[2] := 7; take(a); w_(a[0]); w_(a[1]); w_(a[2]); pk(a as int64, 1); pk(a as int64, 2); w_(len(a)); }
fn f2() { var l: int16[] := [100, -100, 5]; w_(l[1]); pk(l as int64, 2); pk(l as int64, 4); push(l, 9); w_(l[3]); w_(len(l)); }
fn f3() { var d: uint16[]; var i: int64 := 0; while (i < 300) { push(d, i); i += 1; } w_(d[299]); w_(len(d)); pk(d as int64, 2); }
fn f4() { var n: int32[] := new int32[](2); push(n, -5); w_(n[0]); pk(n as int64, 0); var m: int8[] := new int8[3]; m[2] := -1; w_(m[2]); pk(m as int64, 2); }
fn f5() { g[1] := -100; w_(g[1]); pk(g as int64, 1); var s: S := new S(); s.d := new int16[3]; s.d[2] := -7; w_(s.d[2]); push(s.d, 3); w_(s.d[3]); }
fn r(): int8[] { return [10, -20, 30]; }
fn f6() { var c: int8[] := [0, 0]; c := [9, -8]; w_(c[1]); pk(c as int64, 1); var t: int8[] := r(); w_(t[1]); pk(t as int64, 2); take([1, 2]); var s: S := new S(); s.d := [4, -5]; w_(s.d[1]); pk(s.d as int64, 2); var q: int16[] := []; push(q, -2); push(q, 3); w_(q[0]); w_(pop(q)); w_(pop(q)); var v: int32[] := [7, 8]; push(v, -9); w_(v[2]); pk(v as int64, 8); }
fn main(): int64 { f1(); f2(); f3(); f4(); f5(); f6(); PrintStr("\n"c); return 0; }
LYXEOF
cat > "$TMP/il.erw" <<'ERWEOF'
100 -100 7 156 7 4 -100 156 5 9 4 299 300 1 -5 251 -1 255 -100 156 -7 3 -8 248 -20 30 -5 251 -2 3 -2 -9 247 
ERWEOF

cat > "$TMP/misc.lyx" <<'LYXEOF'
import std.ansicht;
var gm: int8[6];
var gl: int16[] := [1, 2, 3];
type B = int8;
type S = struct { f: int8[4]; q: int64; };
fn w(x: int8[4]) { PrintInt(x[2]); x[3] := 9; }
fn r(): int8[] { return [10, 20, 30]; }
fn two(x: [2][3]int8) { PrintInt(x[1][2]); x[1][1] := 5; }
fn take(x: int8[]) { x[1] := 7; }
fn av(v: Ansicht<int8>) { PrintInt(v[0]); PrintInt(v[len(v)-1]); }
fn main(): int64 {
  var m: [2][3]int8; m[1][2] := -4; m[0][0] := 3; two(m); PrintInt(m[1][1]); PrintInt(m[1][2]); PrintInt(m[0][0]); PrintInt(peek8(m as int64 + 16 + 5)); PrintStr(" | "c);
  gm[5] := 6; PrintInt(gm[5]); PrintInt(peek8(gm as int64 + 16 + 5)); gl[1] := -2; PrintInt(gl[1]); PrintInt(gl[2]); PrintStr(" | "c);
  var s: S; s.f[2] := 11; var sa: int8[4]; sa[2] := 11; w(sa); PrintInt(sa[3]); PrintInt(s.f[2]); PrintStr(" | "c);
  var t: int8[] := r(); PrintInt(t[0] + t[2]); t := [1, -2]; PrintInt(t[1]); take(t); PrintInt(t[1]); PrintStr(" | "c);
  var b: B[4]; b[1] := 300; PrintInt(b[1]); PrintInt(peek8(b as int64 + 17)); take(b); PrintInt(b[1]); PrintStr(" | "c);
  var a: int8[4]; a[1] := 5; take(a); PrintInt(a[1]); var c: int8[] := a; PrintInt(c[1]); var v: Ansicht<int8> := a[0..2]; PrintInt(v[1]); av(a[0..3]); av(a[1..1]); PrintStr(" | "c);
  var big: int8[] := new int8[](0 + 1); var i: int64 := 0; while (i < 100000) { push(big, i); i += 1; } PrintInt(big[99999]); PrintInt(len(big)); dispose big; PrintStr(" | "c);
  var i2: int64 := 0; while (i2 < 2000) { var tmp: uint16[]; push(tmp, 1); push(tmp, 2); var q: int8[3]; q[0] := 1; i2 += 1; } PrintStr("ok "c);
  var e: int8[] := []; push(e, -1); PrintInt(e[0]); PrintStr("\n"c);
  return 0;
}
LYXEOF
cat > "$TMP/misc.erw" <<'ERWEOF'
-45-43252 | 66-23 | 11911 | 40-27 | 44447 | 7770077 | -97100000 | ok -1
ERWEOF

cat > "$TMP/f32.lyx" <<'LYXEOF'
import std.ansicht;
var g: f32[3];
type S = class { d: f32[]; };
fn z(x: f32[]) { x[1] := 7.5; }
fn main(): int64 {
  var a: f32[3]; a[0] := 1.5; a[1] := 0.1; a[2] := 2;
  PrintFloat(a[0]); PrintStr(" "c); PrintFloat(a[1]); PrintStr(" "c); PrintFloat(a[2]); PrintStr(" "c); PrintInt(peek32(a as int64 + 16 + 8)); PrintStr(" "c);
  z(a); PrintFloat(a[1]); PrintStr(" "c);
  var l: f32[] := [1.5, 2.5, 3.5]; PrintFloat(l[1]); PrintStr(" "c); push(l, 4.5); PrintFloat(l[3]); PrintFloat(pop(l)); PrintStr(" "c);
  g[2] := 9.5; PrintFloat(g[2]); PrintStr(" "c);
  var s: S := new S(); s.d := new f32[2]; s.d[1] := 3.25; PrintFloat(s.d[1]); push(s.d, 1.25); PrintFloat(s.d[2]); PrintStr(" "c);
  var v: Ansicht<f32> := l[1..2]; PrintFloat(v[0]); PrintFloat(v[1]); PrintStr("\n"c);
  dispose l; dispose s.d; return 0;
}
LYXEOF
cat > "$TMP/f32.erw" <<'ERWEOF'
1.500000 0.100000 2.000000 1073741824 7.500000 2.500000 4.5000004.500000 9.500000 3.2500001.250000 2.5000003.500000
ERWEOF

cat > "$TMP/init.lyx" <<'LYXEOF'
var g1: int8[] := [1, -2, 3];
var g2: int8[4] := [1, -2, 3, 4];
var g3: f32[3] := [1, 2.5, 3.5];
var g4: int16[3] := [0 - 1, 2 + 3, 7];
var n: int64 := 5;
var g5: int32[3] := [n, -n, 2];
var g6: [2][2]uint8;
con C: int8[3] := [7, -8, 9];
type T = struct { a: int8[3]; z: int8; };
fn d(x: int64) { PrintInt(x); PrintStr(" "c); }
fn pk(p: int64, w: int64) { var i: int64 := 0; while (i < w) { d(peek8(p + 16 + i)); i += 1; } PrintStr("| "c); }
fn main(): int64 {
  d(g1[1]); d(g1[2]); d(g2[1]); d(g2[3]); PrintFloat(g3[0]); PrintFloat(g3[1]); PrintFloat(g3[2]); PrintStr(" "c); d(g4[0]); d(g4[1]); d(g4[2]); d(g5[0]); d(g5[1]); d(g5[2]); d(C[1]); d(C[2]); PrintStr("\n"c);
  var a: int8[4] := [1, -2, 3, 4]; d(a[1]); d(a[3]); pk(a as int64, 4);
  var b: f32[3] := [1, 2.5, 3.5]; PrintFloat(b[0]); PrintFloat(b[2]); PrintStr(" "c);
  var k: int64 := 2; var c: uint16[] := [k, 65535, k + 1]; d(c[0]); d(c[1]); d(c[2]); d(len(c)); push(c, 8); d(c[3]);
  var e: int32[] := []; push(e, -5); d(e[0]);
  c := [9, 8]; d(c[1]); d(len(c));
  var t: T; t.z := 1; t.a[0] := -1; t.a[2] := 100; d(t.a[0]); d(t.a[2]); d(t.z);
  var m: [3][2]int16; m[2][1] := -300; m[0][1] := 4; d(m[2][1]); d(m[0][1]); d(m[1][1]); d(peek16(m as int64 + 16 + 10));
  var s: int64 := 0; var big: int8[64]; var i: int64 := 0; while (i < 64) { big[i] := i; i += 1; } i := 0; while (i < 64) { s += big[i]; i += 1; } d(s);
  var sf: f32[64]; i := 0; while (i < 64) { sf[i] := i as f64; i += 1; } var sm: f64 := 0.0; i := 0; while (i < 64) { sm := sm + sf[i]; i += 1; } PrintFloat(sm);
  PrintStr("\n"c); return 0;
}
LYXEOF
cat > "$TMP/init.erw" <<'ERWEOF'
-2 3 -2 4 1.0000002.5000003.500000 -1 5 7 5 -5 2 -8 9 
-2 4 1 254 3 4 | 1.0000003.500000 2 65535 3 3 8 -5 8 2 -1 100 1 -300 4 0 65236 2016 2016.000000
ERWEOF

cat > "$TMP/cq.lyx" <<'LYXEOF'
con C: int32[3] := [7,-8,9];
con D: f32[3] := [1.5,-2.5,3];
con E: int8[3] := [-1,-2,3];
con F: f64[2] := [1.5,-2.5];
con G: int64[2] := [-4,5];
fn main(): int64 { var i: int64 := 1; PrintInt(C[i]); PrintInt(C[2]); PrintFloat(D[0]); PrintFloat(D[i]); PrintFloat(D[2]); PrintInt(E[0]); PrintInt(E[i]); PrintFloat(F[i]); PrintInt(G[i-1]); PrintStr("\n"c); return 0; }
LYXEOF
cat > "$TMP/cq.erw" <<'ERWEOF'
-891.500000-2.5000003.000000-1-2-2.500000-4
ERWEOF

cat > "$TMP/rt.lyx" <<'LYXEOF'
fn main(): int64 { var k: int64 := 3; var x: f32[2] := [k, 1]; PrintFloat(x[0]); con C: int8[3] := [1,-2,3]; PrintInt(C[1]); var l: f32[] := [1]; push(l, 4); PrintFloat(l[0]); PrintFloat(l[1]); var y: f32[] := [k]; PrintFloat(y[0]); PrintStr("\n"c); return 0; }
LYXEOF
cat > "$TMP/rt.erw" <<'ERWEOF'
3.000000-21.0000004.0000003.000000
ERWEOF

cat > "$TMP/zeiger.lyx" <<'LYXEOF'
fn f(x: ^int8[4]) { x^[1] := -3; PrintInt(x^[1]); PrintStr(" "c); }
fn main(): int64 { var a: int8[4]; f(@a); PrintInt(a[1]); PrintStr(" "c); PrintInt(peek8(a as int64 + 17)); PrintStr(" "c);
  var b: int8[3]; b[1] := -5; b[2] := 4; for x in b { PrintInt(x); } PrintStr("\n"c); return 0; }
LYXEOF
cat > "$TMP/zeiger.erw" <<'ERWEOF'
-3 -3 253 0-54
ERWEOF
# Freigabe = Anlage: mit 8 Byte je Element angelegt und mit 1 freigegeben blieben je Aufruf 7 MB liegen.
cat > "$TMP/frei.lyx" <<'LYXEOF'
fn f(): int64 { var q: int8[1000000]; q[0] := 1; q[999999] := 2; return q[0] + q[999999]; }
fn main(): int64 { var i: int64 := 0; var s: int64 := 0; while (i < 3000) { s += f(); i += 1; } PrintInt(s); PrintStr("\n"c); return 0; }
LYXEOF
cat > "$TMP/frei.erw" <<'ERWEOF'
9000
ERWEOF

# #3859: f16/bf16 als Elemente: zwei Byte, Rundung wie in Python (0.1 -> 11878, bf16 1.01 -> 16257).
cat > "$TMP/f16.lyx" <<'LYXEOF'
fn w_(v: f64) { PrintInt((v * 1000000.0) as int64); PrintStr(" "c); }
fn pw(p: int64, i: int64) { PrintInt(peek16(p + 16 + i * 2) & 65535); PrintStr(" "c); }
fn main(): int64 {
  var a: f16[3]; a[0] := 1.0; a[1] := 0.1; pw(a as int64, 1); w_(a[1]);
  var l: f16[] := [1.5, 2]; push(l, 3); push(l, 0.1); w_(l[3]); pw(l as int64, 3); w_(pop(l));
  var b: bf16[2] := [1.01, -2]; w_(b[0]); w_(b[1]); pw(b as int64, 0);
  PrintStr("\n"c); return 0;
}
LYXEOF
cat > "$TMP/f16.erw" <<'ERWEOF'
11878 99975 99975 11878 99975 1007812 -2000000 16257 
ERWEOF

# [N][M]f16: flach, Nachbarn bleiben unberuehrt.
cat > "$TMP/zwei.lyx" <<'LYXEOF'
fn main(): int64 { var a: [2][2]f16; a[1][0] := 0.1; a[0][1] := 1.5; var p: int64 := a as int64;
  var i: int64 := 0; while (i < 4) { PrintInt(peek16(p + 16 + i * 2) & 65535); PrintStr(" "c); i := i + 1; } PrintStr("\n"c); return 0; }
LYXEOF
cat > "$TMP/zwei.erw" <<'ERWEOF'
0 15872 11878 0 
ERWEOF

# $1 Programm, $2 Ziel
lauf() {
  local n="$1" z="$2" run="" opt=()
  [ "$z" != x86_64 ] && opt=(--target="$z")
  case $z in
    arm64) run="$QEMU_ARM64";; riscv) run="$QEMU_RISCV64";;
    linux-i386) run="$QEMU_I386";; linux-arm32) run="$QEMU_ARM";;
    wasm32) run="$NODE";;
  esac
  if [ "$z" != x86_64 ] && [ -z "$run" ]; then nok "$n $z: Emulator fehlt"; return; fi
  if ! ( "$LYXC" --std-path="$ROOT" "${opt[@]}" "$TMP/$n.lyx" -o "$TMP/$n.$z" ) >"$TMP/$n.$z.log" 2>&1; then
    nok "$n $z uebersetzt nicht: $(grep -m1 -i error "$TMP/$n.$z.log" | cut -c1-120)"; return
  fi
  if [ "$z" = wasm32 ]; then timeout 60 "$run" "$TMP/wirt.mjs" "$TMP/$n.$z" main >"$TMP/$n.$z.out" 2>&1
  elif [ "$z" = x86_64 ]; then ( ulimit -v 4000000; timeout 60 "$TMP/$n.$z" ) >"$TMP/$n.$z.out" 2>&1
  else timeout 60 $run "$TMP/$n.$z" >"$TMP/$n.$z.out" 2>&1; fi   # qemu-user braucht Adressraum
  local rc=$?
  if [ $rc = 0 ] && [ "$(cat "$TMP/$n.$z.out")" = "$(cat "$TMP/$n.erw")" ]; then ok "$n $z"
  else nok "$n $z (rc=$rc): $(head -c 300 "$TMP/$n.$z.out" | tr '\n' '|')"; fi
}

for z in x86_64 arm64 riscv linux-i386 linux-arm32 wasm32; do lauf il $z; lauf zeiger $z; done
for z in x86_64 arm64 riscv wasm32; do lauf f16 $z; lauf zwei $z; done
lauf frei x86_64   # ulimit -v 4000000: ein Rest je Aufruf sprengt ihn
# misc (2D, [N]T, Ansicht, dispose): i386/arm32 ohne IRO_FREE, darum nur 64 Bit und wasm.
for z in x86_64 arm64 riscv wasm32; do lauf misc $z; done
# Gleitkomma gibt es auf i386/arm32 nicht, PrintFloat auf wasm32 nicht.
for p in f32 init cq rt; do for z in x86_64 arm64 riscv; do lauf $p $z; done; done

echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" = 0 ]
