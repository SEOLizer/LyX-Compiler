#!/usr/bin/env bash
# tests/f32_speichern_4082_test.sh — #4082: f32/f16/bf16 runden an JEDER
# Speicherstelle wie die schmalen Ganzzahltypen, nicht nur bei `as`.
# Gemessen wird je Stelle der WERT (gegen `d as f32/f16/bf16`), auf x86-64
# (-O0, -O2), arm64 und riscv64; `f64` bleibt unveraendert.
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

cat > "$TMP/v.lyx" <<'LYX'
import std.alloc;
type F = f32;
type S = struct { a: F; b: f16; c: F[2]; e: f32; };
type Box<T> = struct { v: T; };
con CA := 0.1 as f32;
var gI: f32 := 16777217;
fn retL(): f32 { return 16777217; }

var gLit: f32 := 0.1;
var gCon: f32 := 0.05 + 0.05;
var gInt: f32 := 16777217;
var gRun: f32 := mk();
var gAsg: f32;
var gAl: F := 0.1;
var gH: f16 := 0.1;
var gB: bf16 := 0.1;
con CK: f32 := 0.1;
con CH: f16 := 0.1;
con CC := 0.1 as f16;

fn mk(): f64 { return 0.1; }
fn tupV(): (f32, f16) { var t: (f32, f16) := (d(), d()); return t; }
fn hv(a: f32[64], b: f32[64]) { var i: int64 := 0; while (i < 64) { var t: f32 := b[i] * b[i]; a[i] := t + 1.0; i += 1; } }
// Tupelelemente sind fuer sema int64 und tragen die f64-Bits.
fn zahl(b: int64): f64 { var m: int64 := alloc(8); poke64(m, b); return peekf64(m); }
// auch die @fp_reassoc-Summe rundet einen f32-Akkumulator in jedem Schritt.
@fp_reassoc(true)
fn summe(a: f32[64]): f64 { var s: f32 := 0.0; var i: int64 := 0; while (i < 64) { s := s + a[i]; i += 1; } return s; }
fn d(): f64 { return 0.1; }
fn di(): int64 { return 16777217; }

// Ausgabe: 1 = gerundet (ungleich dem f64-Wert), 0 = nicht gerundet
var fails: int64 := 0;
fn r(name: pchar, x: f64, want: f64) {
  if (x != want) { PrintStr(name); PrintStr(" FAIL\n"c); fails += 1; }
}
fn par(p: f32, w: f64) { r("param"c, p, w); }
fn par7(a: int64, b: int64, c: int64, e: int64, f: int64, g: int64, p: f32, w: f64) { r("param7"c, p, w); }
fn parH(p: f16, q: bf16, wh: f64, wb: f64) { r("paramH"c, p, wh); r("paramB"c, q, wb); }
fn parAsg(p: f32, w: f64) { p := d(); r("paramAsg"c, p, w); }
fn ret(): f32 { return d(); }
fn retH(): f16 { return d(); }
fn retA(): F { return d(); }
fn kl(p: f32): f32 { return p; }
type K = class {
  x: int64;
  fn m(p: f32, w: f64) { r("mparam"c, p, w); }
  fn mr(): f32 { return d(); }
  static fn sr(): f32 { return d(); }
};
fn id<T>(v: T): T { var t: T := v; return t; }

fn main(): int64 {
  var wf: f64 := d() as f32;
  var wh: f64 := d() as f16;
  var wb: f64 := d() as bf16;
  var wi: f64 := 16777216.0;
  if (wf == d()) { PrintStr("as f32 rundet nicht\n"c); }

  var a: f32 := d();   r("init"c, a, wf);
  var l: f32 := 0.1;   r("initLit"c, l, wf);
  var al: F := d();    r("alias"c, al, wf);
  var h: f16 := d();   r("initH"c, h, wh);
  var b: bf16 := d();  r("initB"c, b, wb);
  var z: f32 := 0.0; z := d(); r("asg"c, z, wf);
  var zh: f16 := 0.0; zh := d(); r("asgH"c, zh, wh);
  var p: f32 := 1.0; p += d(); r("plus"c, p, (1.0 + d()) as f32);
  var q: f32 := 1.0; q *= d(); r("mal"c, q, (1.0 * d()) as f32);
  r("gLit"c, gLit, wf);
  r("gCon"c, gCon, (0.05 + 0.05) as f32);
  r("gInt"c, gInt, wi);
  r("gRun"c, gRun, wf);
  gAsg := d(); r("gAsg"c, gAsg, wf);
  r("gAl"c, gAl, wf);
  r("gH"c, gH, wh);
  r("gB"c, gB, wb);
  
  r("CK"c, CK, wf);
  r("CH"c, CH, wh);
  r("CC"c, CC, wh);
  con LK: f32 := 0.1; r("LK"c, LK, wf);
  par(d(), wf);
  par(0.1, wf);
  par7(1,2,3,4,5,6, d(), wf);
  parH(d(), d(), wh, wb);
  parAsg(1.0, wf);
  r("ret"c, ret(), wf);
  r("retH"c, retH(), wh);
  r("retA"c, retA(), wf);
  r("inl"c, kl(d()), wf);
  var k: K := new K(); k.m(d(), wf); r("mret"c, k.mr(), wf); r("sret"c, K.sr(), wf);
  var lam := fn(p2: f32): f32 { r("lparam"c, p2, d() as f32); return d(); };
  r("lret"c, lam(d()), wf);
  var cap: f32 := 0.0; cap := d();
  var capIn := fn(): int64 { r("capRead"c, cap, d() as f32); cap := d(); r("capAsg"c, cap, d() as f32); cap += 1.0; r("capPlus"c, cap, (((d() as f32) as f64) + 1.0) as f32); return 0; };
  capIn();
  r("gen"c, id<f32>(d()), wf);
  var f8: int8 := 300; r("int8"c, f8 as f64, 44.0);

  var s: f32 := 0.0; var k2: int64 := 0; while (k2 < 10) { s += d(); k2 += 1; }
  var sr: f64 := 0.0; k2 := 0; while (k2 < 10) { sr := (sr + d()) as f32; k2 += 1; } r("loop"c, s, sr);
  var fr: f32 := 0.0; for i := 0 to 9 { fr := fr + d(); } r("forSum"c, fr, sr);
  var li: f32 := 16777217; r("litInit"c, li, wi);
  li := 0.0; li := 16777217; r("litAsg"c, li, wi);
  gAsg := 16777217; r("litGAsg"c, gAsg, wi);
  r("litG"c, gI, wi);
  par(16777217, wi); r("litRet"c, retL(), wi);
  r("conCast"c, CA, wf);
  var s2: S; s2.a := d(); s2.b := d(); s2.c[0] := d(); s2.e := d();
  r("feldAlias"c, s2.a, wf); r("feld16"c, s2.b, wh); r("feldAliasArr"c, s2.c[0], wf); r("feldF32"c, s2.e, wf);
  s2.a := 16777217; r("feldAliasInt"c, s2.a, wi);
  var aa: F[2]; aa[0] := d(); r("aliasArr"c, aa[0], wf);
  var dy: f32[] := []; append(dy, d()); r("append"c, dy[0], wf);
  var bx: Box<f32>; bx.v := d(); r("boxFeld"c, bx.v, wf);
  var ra: f32[64]; var ri: int64 := 0; while (ri < 64) { ra[ri] := 16777216.0; if (ri % 2 == 1) { ra[ri] := 1.0; } ri += 1; }
  var rs: f64 := 0.0; ri := 0; while (ri < 64) { rs := (rs + ra[ri]) as f32; ri += 1; } r("reassoc"c, summe(ra), rs);
  var tx, ty := tupV(); r("tupVar"c, zahl(tx), d() as f32); r("tupVar16"c, zahl(ty), d() as f16);
  var ha: f32[64]; var hb: f32[64]; var hi: int64 := 0; while (hi < 64) { hb[hi] := 4097.0; hi += 1; }
  hv(ha, hb); r("helfer"c, ha[5], 16785408.0);
  var ff: f64 := d(); r("f64bleibt"c, ff, 0.1);
  PrintStr("fails="c); PrintInt(fails); PrintStr("\n"c);
  return fails;
}
LYX

lauf() {   # name flags emulator
  if ! ( cd "$ROOT" && "$LYXC" $2 "$TMP/v.lyx" --std-path="$ROOT" -o "$TMP/v.$1" ) >"$TMP/$1.log" 2>&1; then
    nok "$1 uebersetzt nicht: $(grep -m1 -i error "$TMP/$1.log")"; return; fi
  got="$(timeout 60 $3 "$TMP/v.$1" 2>&1)"
  if [ "$got" = "fails=0" ]; then ok "$1"; else nok "$1: $(echo "$got" | tr '\n' ' ')"; fi
}
lauf x86_64    ""                 ""
lauf x86_64_O2 "-O2"              ""
lauf arm64     "--target=arm64"   "$QEMU_ARM64"
lauf riscv64   "--target=riscv64" "$QEMU_RISCV64"
lauf arm64_O2   "--target=arm64 -O2"   "$QEMU_ARM64"
lauf riscv64_O2 "--target=riscv64 -O2" "$QEMU_RISCV64"

# Ueber die Unit-Grenze: pub con/var/type, Parameter, Rueckgabe, Alias auf f16.
cat > "$TMP/uu.lyx" <<'LYX'
unit uu;
pub con K: f32 := 0.1;
pub con KH: f16 := 0.1;
pub var V: f32 := 0.1;
pub type F = f32;
pub type H = f16;
pub fn par(p: f32): f64 { return p; }
pub fn ret(): f32 { return 0.1; }
pub fn alias(p: F): F { return p; }
LYX
cat > "$TMP/m.lyx" <<'LYX'
import uu;
type G = f16;
type S = struct { h: G; };
var gh: G := 0.1;
fn d(): f64 { return 0.1; }
fn r(n: pchar, x: f64, w: f64) { if (x != w) { PrintStr(n); PrintStr(" FAIL "c); } }
fn pg(p: G, w: f64) { r("paramH"c, p, w); }
fn rg(): G { return d(); }
fn main(): int64 {
  var w: f64 := d() as f32; var h: f64 := d() as f16;
  r("uK"c, K, w); r("uKH"c, KH, h); r("uV"c, V, w); V := d(); r("uVasg"c, V, w);
  r("uPar"c, par(d()), w); r("uRet"c, ret(), w); r("uAlias"c, alias(d()), w);
  var f: F := d(); r("uTypF"c, f, w);
  var uh: H := d(); r("uTypH"c, uh, h);
  var a: G := d(); r("localH"c, a, h); a := d(); r("asgH"c, a, h); r("gH"c, gh, h);
  pg(d(), h); r("retH"c, rg(), h); var s: S; s.h := d(); r("fieldH"c, s.h, h);
  r("castH"c, d() as G, h); r("castUH"c, d() as H, h);
  var ar: G[2]; ar[0] := d(); r("arrH"c, ar[0], h);
  var dy: G[] := []; append(dy, d()); r("appH"c, dy[0], h);
  dy[0] := d(); r("dynH"c, dy[0], h);
  PrintStr("ende\n"c);
  return 0;
}
LYX
for z in "x86_64::" "arm64:--target=arm64:$QEMU_ARM64" "riscv64:--target=riscv64:$QEMU_RISCV64"; do
  IFS=: read -r n flag emu <<<"$z"
  if ! ( cd "$ROOT" && "$LYXC" $flag "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/m.$n" ) >"$TMP/m.log" 2>&1; then
    nok "Unit $n uebersetzt nicht: $(grep -m1 -i error "$TMP/m.log")"; continue; fi
  got="$(timeout 60 $emu "$TMP/m.$n" 2>&1)"
  if [ "$got" = "ende" ]; then ok "Unit $n"; else nok "Unit $n: $got"; fi
done

# wasm32 (ohne Closures) und lyxos (LBF-Lader): selbstpruefend, rc 77.
cat > "$TMP/w.lyx" <<'LYX'
unit main;
type F = f32;
var gL: f32 := 0.1;
var gR: f32 := mk();
var gA: f32;
con CK: f32 := 0.1;
con CC := 0.1 as f16;
fn mk(): f64 { return 0.1; }
fn d(): f64 { return 0.1; }
var gF: int64;
fn r(n: pchar, x: f64, w: f64) { if (x != w) { gF := gF + 1; } }
fn par(p: f32, h: f16, w: f64, wh: f64) { r("par"c, p, w); r("parH"c, h, wh); }
fn ret(): f32 { return d(); }
fn retH(): bf16 { return d(); }
fn main(): int64 {
  var w: f64 := d() as f32; var wh: f64 := d() as f16;
  var a: f32 := d(); r("init"c, a, w);
  var h: f16 := 0.0; h := d(); r("asgH"c, h, wh);
  r("gL"c, gL, w); r("gR"c, gR, w); gA := d(); r("gA"c, gA, w);
  r("CK"c, CK, w); r("CC"c, CC, wh);
  par(d(), d(), w, wh); r("ret"c, ret(), w); r("retH"c, retH(), d() as bf16);
  var i: f32 := 16777217; r("int"c, i, 16777216.0);
  if (gF == 0) { return 77; } return gF;
  return 0;
}
LYX
NODE="$(command -v node || command -v nodejs)"
cat > "$TMP/wirt.mjs" <<'JS'
import fs from 'fs';
let mem;
const env = { write:()=>0, random:(p,l)=>l, exit:(c)=>{process.exit(c);} };
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), {env});
mem = inst.exports.memory; process.exit(Number(inst.exports.main()));
JS
if [ -z "$NODE" ]; then nok "node fehlt -- wasm32 nicht gemessen"
elif ! ( cd "$ROOT" && "$LYXC" --target=wasm32 "$TMP/w.lyx" --std-path="$ROOT" -o "$TMP/w.wasm" ) >"$TMP/w.log" 2>&1; then
  nok "wasm32 uebersetzt nicht: $(grep -m1 -i error "$TMP/w.log")"
else
  "$NODE" "$TMP/wirt.mjs" "$TMP/w.wasm"; rc=$?
  if [ "$rc" = 77 ]; then ok wasm32; else nok "wasm32: rc=$rc statt 77"; fi
fi
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/w.lbf"c); return 111; }' "$TMP" > "$TMP/run.lyx"
if ! ( cd "$ROOT" && "$LYXC" --target=lyxos "$TMP/w.lyx" --std-path="$ROOT" -o "$TMP/w.lbf" && "$LYXC" "$TMP/run.lyx" --std-path="$ROOT" -I "$ROOT" -o "$TMP/run" ) >"$TMP/lx.log" 2>&1; then
  nok "lyxos uebersetzt nicht: $(grep -m1 -i error "$TMP/lx.log")"
else
  "$TMP/run" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 77 ]; then ok "lyxos (LBF-Lader)"; else nok "lyxos: rc=$rc statt 77"; fi
fi

# Ohne Gleitkommabackend wird eine f32-Variable abgewiesen statt ungerundet gefuehrt.
for t in f32 f16; do
printf 'unit main;\nfn main(): int64 { var f: %s := 0.5; return 0; }\n' $t > "$TMP/no.lyx"
for z in esp32 arm-cm4; do
  if ( cd "$ROOT" && "$LYXC" --target=$z "$TMP/no.lyx" --std-path="$ROOT" -o "$TMP/no.$z" ) >"$TMP/no.log" 2>&1; then
    nok "$z: f32-Variable angenommen"
  elif grep -Eq '#3806|#4026' "$TMP/no.log"; then ok "$z weist ab"
  else nok "$z: andere Meldung: $(grep -m1 -i error "$TMP/no.log")"; fi
done
done

# #4082 Rest: Alias aus einer IMPORTIERTEN Unit als Array-Element (8-Byte-Platz, gerundet).
cat > "$TMP/u82.lyx" <<'LYX'
unit u82;
pub type S = f32;
pub type H = bf16;
LYX
cat > "$TMP/imp.lyx" <<'LYX'
import u82;
type B = struct { a: S[2]; };
var gd: S[] := [0.1, 0.1];
var gr: S[2] := [mk(), 0.0];
var fails: int64 := 0;
fn mk(): f64 { return 0.1; }
fn r(x: f64, want: f64, n: pchar) { if (x != want) { PrintStr(n); PrintStr(" FAIL\n"c); fails += 1; } }
fn main(): int64 {
  var d: f64 := 0.1;
  var w: f64 := d as f32;
  var a: S[3] := [d, d, d]; r(a[0], w, "lit"c);
  a[1] := d; r(a[1], w, "set"c);
  a[2] := 0.0; a[2] += d; r(a[2], w, "plus"c);
  var v: S[] := []; v.push(d); r(v[0], w, "push"c);
  append(v, d); r(v[1], w, "append"c);
  var h: H[1] := [0.0]; h[0] := d; r(h[0], d as bf16, "bf16"c);
  r(gd[1], w, "glit"c); gd[0] := d; r(gd[0], w, "gset"c); r(gr[0], w, "grun"c);
  var b: B; b.a[0] := d; r(b.a[0], w, "feld"c);
  var n: S[] := new S[2]; n[0] := 16777217; r(n[0], 16777216.0, "ganz"c);
  if (fails == 0) { return 77; }
  return 1;
}
LYX
for z in x86 arm64 riscv; do
  f=""; lauf=""; [ $z = arm64 ] && { f=--target=arm64; lauf="$QEMU_ARM64"; }; [ $z = riscv ] && { f=--target=riscv; lauf="$QEMU_RISCV64"; }
  if ! ( cd "$ROOT" && "$LYXC" $f "$TMP/imp.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/imp.$z" ) >"$TMP/imp.log" 2>&1; then
    nok "Alias importiert $z uebersetzt nicht: $(grep -m1 -i error "$TMP/imp.log")"; continue
  fi
  out=$($lauf "$TMP/imp.$z" 2>&1); rc=$?
  if [ $rc = 77 ]; then ok "Alias importiert $z"; else nok "Alias importiert $z: rc=$rc $(echo "$out" | tr '\n' ' ')"; fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
