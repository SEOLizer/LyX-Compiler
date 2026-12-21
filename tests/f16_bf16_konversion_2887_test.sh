#!/usr/bin/env bash
# tests/f16_bf16_konversion_2887_test.sh — f16/bf16 als Ablageformat (#2887 Schritt 1).
#
# Gemessen wird der WERT aller vier Konversionen: alle 65536 f16- und
# bf16-Muster hin; zurueck jede Mitte zwischen zwei Nachbarmustern (+-1
# f32-ulp) und 400000 f64-Zufallsmuster samt NaN/Inf. Verglichen werden
# Pruefsummen. Ihre Herkunft ist eine unabhaengige Referenz in C (F16C
# _cvtsh_ss/_cvtss_sh, gcc __bf16); sie steht unten und rechnet sie nach,
# wo gcc und F16C vorhanden sind.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
ulimit -c 0

cat > "$TMP/soll.txt" <<'EOF'
-1157531389100212224
5022857802509647872
733629236510518982
-1981436868118135546
2694745965982604062
-6411565184022243961
32256
32704
32768
EOF

cat > "$TMP/k.lyx" <<'EOF'
import std.io;
fn h(acc: int64, v: int64): int64 { return (acc ^ v ^ ((v >> 32) & 4294967295)) * 1099511628211 + 1; }
fn main(): int64 {
  var buf: int64 := alloc(16);
  var i: int64 := 0;
  var a: int64 := 0; var b: int64 := 0;
  while (i < 65536) {
    var x: f64 := f16_to_f32(i);
    pokef64(buf, x); a := h(a, peek64(buf));
    var y: f64 := bf16_to_f32(i);
    pokef64(buf, y); b := h(b, peek64(buf));
    i := i + 1;
  }
  PrintInt(a); PrintLn("");
  PrintInt(b); PrintLn("");
  // Rueckrichtung: je 16-Bit-Grenze das Mittel zweier Nachbarn, +-1 f32-ulp,
  // und dieselben Muster als f64-Bits mit Zusatzbits (Doppelrundung), dazu NaN.
  var c: int64 := 0; var d: int64 := 0;
  i := 0;
  while (i < 65535) {
    var k: int64 := 0 - 1;
    while (k <= 1) {
      pokef64(buf, f16_to_f32(i)); var p: int64 := peek64(buf);
      pokef64(buf, f16_to_f32(i + 1)); var q: int64 := peek64(buf);
      var mitte: int64 := p + (q - p) / 2;
      poke64(buf, mitte + k * 536870912);
      c := h(c, f32_to_f16(peekf64(buf)));
      pokef64(buf, bf16_to_f32(i)); p := peek64(buf);
      pokef64(buf, bf16_to_f32(i + 1)); q := peek64(buf);
      mitte := p + (q - p) / 2;
      poke64(buf, mitte + k * 536870912);
      d := h(d, f32_to_bf16(peekf64(buf)));
      k := k + 1;
    }
    i := i + 1;
  }
  PrintInt(c); PrintLn("");
  PrintInt(d); PrintLn("");
  // Zufallsmuster ueber alle f64-Bereiche + Sonderwerte
  var e: int64 := 0; var g: int64 := 0; var z: int64 := 88172645463325252;
  i := 0;
  while (i < 400000) {
    z := z ^ (z << 13); z := z ^ ((z >> 7) & 144115188075855871); z := z ^ (z << 17);
    var w: int64 := z;
    if (i % 2 == 0) { w := (z & 0x800FFFFFFFFFFFFF) | ((0x35E + (i % 100)) << 52); }
    if (i % 1001 == 0) { w := z | 0x7FF0000000000000; }
    poke64(buf, w);
    e := h(e, f32_to_f16(peekf64(buf)));
    g := h(g, f32_to_bf16(peekf64(buf)));
    i := i + 1;
  }
  PrintInt(e); PrintLn("");
  PrintInt(g); PrintLn("");
  poke64(buf, 0x7FF0000020000000); PrintInt(f32_to_f16(peekf64(buf))); PrintLn("");
  PrintInt(f32_to_bf16(peekf64(buf))); PrintLn("");
  poke64(buf, 0x8000000000000000); PrintInt(f32_to_f16(peekf64(buf))); PrintLn("");
  return 0;
}
EOF

cat > "$TMP/ref.c" <<'EOF'
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <immintrin.h>
typedef uint64_t u64;
static u64 H(u64 a,u64 v){return (a^v^(v>>32))*1099511628211ULL+1;}
static u64 bits(double d){u64 u;memcpy(&u,&d,8);return u;}
static double dbl(u64 u){double d;memcpy(&d,&u,8);return d;}
static double f16r(unsigned h){return (double)_cvtsh_ss(h);}
static unsigned f16w(double d){return _cvtss_sh((float)d,0);}
static double bfr(unsigned h){uint32_t u=(h&0xffff)<<16;float f;memcpy(&f,&u,4);return (double)f;}
static unsigned bfw(double d){volatile float f=(float)d;
  if(isnan(f)){uint32_t u;memcpy(&u,(void*)&f,4);return (u>>16)|0x40;}
  __bf16 b=(__bf16)f;uint16_t r;memcpy(&r,&b,2);return r;}
int main(){u64 a=0,b=0,c=0,d=0,e=0,g=0;
 for(unsigned i=0;i<65536;i++){a=H(a,bits(f16r(i)));b=H(b,bits(bfr(i)));}
 printf("%lld\n%lld\n",(long long)a,(long long)b);
 for(unsigned i=0;i<65535;i++)for(long k=-1;k<=1;k++){
  int64_t p=bits(f16r(i)),q=bits(f16r(i+1));c=H(c,f16w(dbl((u64)(p+(q-p)/2+k*536870912))));
  p=bits(bfr(i));q=bits(bfr(i+1));d=H(d,bfw(dbl((u64)(p+(q-p)/2+k*536870912))));}
 printf("%lld\n%lld\n",(long long)c,(long long)d);
 int64_t z=88172645463325252LL;
 for(long i=0;i<400000;i++){z^=(int64_t)((u64)z<<13);z^=(z>>7)&144115188075855871LL;z^=(int64_t)((u64)z<<17);
  u64 w=z;if(i%2==0)w=((u64)z&0x800FFFFFFFFFFFFFULL)|((u64)(0x35E +(i%100))<<52);
  if(i%1001==0)w=(u64)z|0x7FF0000000000000ULL;
  e=H(e,f16w(dbl(w)));g=H(g,bfw(dbl(w)));}
 printf("%lld\n%lld\n",(long long)e,(long long)g);
 printf("%u\n%u\n%u\n",f16w(dbl(0x7FF0000020000000ULL)),bfw(dbl(0x7FF0000020000000ULL)),f16w(-0.0));}
EOF
if grep -qw f16c /proc/cpuinfo && command -v gcc >/dev/null && gcc -O1 -mf16c -fsignaling-nans "$TMP/ref.c" -o "$TMP/ref" 2>/dev/null; then
  if "$TMP/ref" | cmp -s - "$TMP/soll.txt"; then ok "C-Referenz bestaetigt die Sollwerte"; else no "C-Referenz weicht von den Sollwerten ab"; fi
else echo "SKIP: C-Referenz (kein gcc mit F16C)"; fi

bau() { "$LYXC" "$TMP/$1" --std-path="$ROOT" -o "$TMP/$2" "${@:3}" >"$TMP/$2.log" 2>&1; }
werte() { # name lauf...
  local name="$1"; shift
  if "$@" >"$TMP/ist.txt" 2>&1 && cmp -s "$TMP/ist.txt" "$TMP/soll.txt"; then ok "$name: Werte"
  else no "$name: Werte"; paste "$TMP/soll.txt" "$TMP/ist.txt" | head -12; fi
}

bau k.lyx x && werte "x86-64 ohne Zusage" "$TMP/x" || no "x86-64 baut nicht"
if bau k.lyx f --target-cpu=f16c; then
  if grep -qw f16c /proc/cpuinfo; then werte "x86-64 mit f16c" "$TMP/f"; else echo "SKIP: Host ohne F16C"; fi
else no "--target-cpu=f16c baut nicht"; fi
for z in "arm64 ${QEMU_ARM64:-qemu-fehlt}" "riscv ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  if ! command -v "$2" >/dev/null; then echo "SKIP: $2 fehlt"
  elif bau k.lyx "$1" --target="$1"; then werte "$1" "$2" "$TMP/$1"; else no "$1 baut nicht"; fi
done
NODE="$(command -v node || command -v nodejs)"
if [ -z "$NODE" ]; then echo "SKIP: node fehlt (wasm32)"
elif bau k.lyx w.wasm --target=wasm32; then
  cat > "$TMP/wirt.mjs" <<'EOF'
import fs from 'fs';
let mem;
const env = {
  write: (fd, p, n) => { process.stdout.write(new TextDecoder().decode(new Uint8Array(mem.buffer, p, n))); },
  random: (p, n) => { globalThis.crypto.getRandomValues(new Uint8Array(mem.buffer, p, n)); return n; },
  exit: (c) => { process.exitCode = c; throw new Error("exit"); },
};
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(process.argv[2])), { env });
mem = inst.exports.memory;
inst.exports.main();
EOF
  werte "wasm32" "$NODE" "$TMP/wirt.mjs" "$TMP/w.wasm"
else no "wasm32 baut nicht"; fi

# Das Tor am Erzeugnis, beide Seiten: VCVTPH2PS / VCVTPS2PH nur mit Zusage f16c.
hat() { od -An -v -tx1 "$TMP/$1" | tr -d ' \n' | grep -q "$2"; }
PH2PS=c4e27913c0; PS2PH=c4e3791dc000
hat x $PH2PS || hat x $PS2PH && no "ohne Zusage steht F16C im Erzeugnis" || ok "ohne Zusage kein F16C"
hat f $PH2PS && hat f $PS2PH && ok "mit f16c beide Befehle" || no "mit f16c fehlt ein Befehl"
printf 'fn main(): int64 { return f32_to_f16(1.0) - 15360; }\n' > "$TMP/a.lyx"
printf '@cpu(f16c)\n' | cat - "$TMP/a.lyx" > "$TMP/af.lyx"
printf '@cpu(avx2)\n' | cat - "$TMP/a.lyx" > "$TMP/a2.lyx"
bau af.lyx af && hat af $PS2PH && ok "@cpu(f16c) schaltet" || no "@cpu(f16c) schaltet nicht"
bau a2.lyx a2 && ! hat a2 $PS2PH && ok "@cpu(avx2) sagt f16c nicht zu" || no "@cpu(avx2) sagt f16c zu"

# Argumente und Abweisungen.
cat > "$TMP/arg.lyx" <<'EOF'
import std.io;
fn main(): int64 { PrintInt(f32_to_bf16(3)); PrintLn(""); return 0; }
EOF
bau arg.lyx arg && [ "$("$TMP/arg")" = 16448 ] && ok "Ganzzahlliteral wird umgewandelt" || no "Ganzzahlliteral"
abweisen() { # name text quelle flags...
  printf '%s\n' "$3" > "$TMP/n.lyx"
  if bau n.lyx n "${@:4}"; then no "$1: angenommen"
  elif grep -q "$2" "$TMP/n.log"; then ok "$1"
  else no "$1: falsche Meldung"; grep error "$TMP/n.log"; fi
}
abweisen "int64-Variable an f32_to_f16" "f32 erwartet" 'fn main(): int64 { var n: int64 := 3; return f32_to_f16(n); }'
abweisen "f64 an f16_to_f32" "int64 erwartet" 'fn main(): int64 { var x := f16_to_f32(1.5); return 0; }'
abweisen "f32_to_f16 in f32" "f32 erwartet, int64 gegeben" 'fn main(): int64 { var s: f32 := f32_to_f16(1.0); return 0; }'
abweisen "f16_to_f32 in int64" "int64 erwartet, f32 gegeben" 'fn main(): int64 { var k: int64 := f16_to_f32(15360); return 0; }'
cat > "$TMP/typ.lyx" <<'EOF'
import std.io;
fn k(x: f32): int64 { return f32_to_bf16(x); }
fn main(): int64 {
  var x: f64 := f16_to_f32(81920);   // Bits oberhalb 15 zaehlen nicht: 2.0
  var y := bf16_to_f32(16256);
  PrintInt(x as int64); PrintInt(y as int64); PrintInt(k(f16_to_f32(15360))); PrintLn("");
  return 0;
}
EOF
for t in "" --target=arm64; do
  r=${QEMU_ARM64:-qemu-fehlt}; [ -z "$t" ] && r=env
  command -v $r >/dev/null || continue
  bau typ.lyx typ $t && [ "$($r "$TMP/typ")" = 2116256 ] && ok "angenommene Formen ${t:-x86-64}" || no "angenommene Formen ${t:-x86-64}"
done
abweisen "zwei Argumente" "zu viele Argumente" 'fn main(): int64 { return f32_to_bf16(1.0, 2.0); }'
abweisen "f16c mit zwei Stufen" "f16c ebenso" $'@cpu(baseline, avx2, f16c)\nfn main(): int64 { return 0; }'
abweisen "lyxos ohne Umsetzung" "f16/bf16-Konversion gibt es auf diesem Ziel nicht" 'fn main(): int64 { return f32_to_f16(1.0); }' --target=lyxos

# std.cpu.features: CpuHasF16C folgt der CPU, in beide Richtungen.
cat > "$TMP/c.lyx" <<'EOF'
import std.cpu.features;
import std.io;
fn main(): int64 { PrintInt(CpuHasF16C()); PrintLn(""); return 0; }
EOF
if bau c.lyx c; then
  soll=0; grep -qw f16c /proc/cpuinfo && soll=1
  [ "$("$TMP/c")" = "$soll" ] && ok "CpuHasF16C = $soll" || no "CpuHasF16C != $soll"
  if command -v qemu-x86_64 >/dev/null; then
    [ "$(qemu-x86_64 -cpu qemu64 "$TMP/c")" = 0 ] && ok "CpuHasF16C = 0 auf qemu64" || no "CpuHasF16C auf qemu64"
  fi
else no "c.lyx baut nicht"; fi

echo "f16_bf16_konversion_2887: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
