#!/usr/bin/env bash
# tests/vlibm_pow_sonderfaelle_4029_test.sh -- #4029: pow-Sonderfaelle (0, -0, Inf,
# NaN, negative Basis, Subnormale, Ueber-/Unterlauf) in jeder Bahn des Kerns samt
# Rest-Durchgang bitgleich zur skalaren lmPow, und lmPow gegen libm (<= 4 ULP).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
python3 -I - "$T/pw.lyx" "$T/soll" <<'PY'
import sys,struct,math,ctypes
m=ctypes.CDLL("libm.so.6"); m.pow.restype=ctypes.c_double; m.pow.argtypes=[ctypes.c_double]*2
bits=lambda f:struct.unpack('<q',struct.pack('<d',f))[0]
inf=float('inf');nan=float('nan')
V=[0.0,-0.0,1.0,-1.0,inf,-inf,nan,2.0,-2.0,0.5,-0.5,3.0,-3.0,-8.0,1.0/3,5e-324,-5e-324,2.2250738585072014e-308,1e308,-1e308,64.0,65.0,-1074.0,1023.0,1024.0,1e-300,9007199254740993.0,1.0000000000000002,0.9999999999999999,700.0,-745.0]
P=[(x,y) for x in V for y in V]
n=len(P)
s=["import std.io;","import std.alloc;","import std.libm;","import std.mathx;","fn lade(x: int64, y: int64) {"]
for k,(x,y) in enumerate(P):
    s.append("  poke64(x + %d, %s); poke64(y + %d, %s);"%(k*8,hex(bits(x)&(2**64-1)),k*8,hex(bits(y)&(2**64-1))))
s.append("}")
s.append("""fn schleife(x: int64, y: int64, z: int64, n: int64) { for i := 0 to n - 1 do { pokef64(z + i * 8, lmPow(peekf64(x + i * 8), peekf64(y + i * 8))); } }
fn main(): int64 {
  var N: int64 := %d;
  var x: int64 := alloc(N * 8 + 64); var y: int64 := alloc(N * 8 + 64); var z: int64 := alloc(N * 8 + 64);
  lade(x, y);
  // Versatz 0 und 1: jeder Fall in jeder Bahn, ungerade Laenge = Rest-Durchgang
  var v: int64 := 0;
  while (v < 2) {
    schleife(x + v * 8, y + v * 8, z, N - v);
    var i: int64 := 0;
    while (i < N - v) {
      var s: f64 := lmPow(peekf64(x + (i + v) * 8), peekf64(y + (i + v) * 8));
      var t: int64 := alloc(8); pokef64(t, s);
      PrintInt(peek64(z + i * 8)); Print(" "c); PrintIntLn(peek64(t));
      free(t, 8);
      i := i + 1;
    }
    v := v + 1;
  }
  return 0;
}""" % n)
open(sys.argv[1],'w').write("\n".join(s)+"\n")
open(sys.argv[2],'w').write("\n".join("%r %r %d"%(x,y,bits(m.pow(x,y))) for x,y in P)+"\n")
PY
"$LYXC" --std-path="$ROOT" "$T/pw.lyx" -o "$T/pw" > "$T/log" 2>&1 || { echo "FAIL uebersetzt nicht: $(head -3 "$T/log")"; exit 1; }
timeout 60 "$T/pw" > "$T/ist" || { echo "FAIL Lauf"; exit 1; }
r="$(python3 -I - "$T/ist" "$T/soll" <<'PY'
import sys,struct
d=lambda b:struct.unpack('<d',struct.pack('<q',b))[0]
soll=[l.split() for l in open(sys.argv[2])]
ist=[tuple(map(int,l.split())) for l in open(sys.argv[1])]
N=len(soll); kv=0; bad=[]
for i,(a,b) in enumerate(ist):
    k=i if i<N else i-N+1
    if a!=b: kv+=1
    if i<N:
        x,y,s=soll[k]; s=int(s); v=d(b); w=d(s)
        nan=v!=v and w!=w
        ulp=abs(b-s)
        if not nan and (ulp>4 or (v!=v)!=(w!=w)): bad.append((x,y,v,w))
print(len(ist),kv,len(bad))
PY
)"
# 961 Paare, zwei Versaetze (1921 Zeilen), 0 Abweichungen Kern/skalar und skalar/libm
[ "$r" = "1921 0 0" ] && { echo "PASS pow-Sonderfaelle: $r"; exit 0; }
echo "FAIL pow-Sonderfaelle: $r (soll 1921 0 0)"; exit 1
