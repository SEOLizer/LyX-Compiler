#!/usr/bin/env python3
"""Sollwerte fuer tests/complex_annexg_test.lyx (#2902, #2903).

Funktionen mit Schnitt: Pythons cmath UND glibc; CxPow: cpow. Multiplikation und
Division: glibc ueber ein C-Programm (cmath rechnet Unendlichkeiten teils anders). Braucht gcc.
Zeile: "<op> <are> <aim> <bre> <bim> <sre> <sim>", Bitmuster hex.
"""
import cmath, itertools, math, pathlib, struct, subprocess, tempfile

def b(x): return "%016x" % struct.unpack("<Q", struct.pack("<d", x))[0]

C = r'''
#include <complex.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
static void h(double x){unsigned long long u;memcpy(&u,&x,8);printf(" %016llx",u);}
int main(void){
  double w[]={0.0,-0.0,1.0,-1.0,INFINITY,-INFINITY,NAN};
  for(int i=0;i<7;i++)for(int j=0;j<7;j++)for(int k=0;k<7;k++)for(int l=0;l<7;l++){
    volatile double complex a=CMPLX(w[i],w[j]), c=CMPLX(w[k],w[l]);
    for(int op=0;op<2;op++){
      double complex r = op ? a/c : a*c;
      printf("%s",op?"div":"mul"); h(w[i]);h(w[j]);h(w[k]);h(w[l]);h(creal(r));h(cimag(r)); printf("\n");
    }
  }
  /* #2903: die vier Ueber-/Unterlauffaelle */
  double g[4][4]={{1e200,1e200,1e200,1e200},{1e-320,1e-320,1e-320,1e-320},{1e300,1,1e-300,1},{1e200,1e200,1,0}};
  for(int i=0;i<4;i++){
    volatile double complex a=CMPLX(g[i][0],g[i][1]), c=CMPLX(g[i][2],g[i][3]);
    double complex r=a/c;
    printf("div"); h(g[i][0]);h(g[i][1]);h(g[i][2]);h(g[i][3]);h(creal(r));h(cimag(r)); printf("\n");
  }
  /* Schnitte: glibc als zweite Gegenstelle neben cmath (#2902) */
  double v[]={0.0,-0.0,0.5,-0.5,1.0,-1.0,2.0,-2.0,1e-8,-100.0};
  double complex (*f[])(double complex)={csqrt,clog,casin,cacos,catan,casinh,cacosh,catanh};
  const char*n[]={"sqrt","log","asin","acos","atan","asinh","acosh","atanh"};
  for(int k=0;k<8;k++)for(int i=0;i<10;i++)for(int j=0;j<10;j++){
    volatile double complex a=CMPLX(v[i],v[j]);
    double complex r=f[k](a);
    printf("%s",n[k]); h(v[i]);h(v[j]);h(0.0);h(0.0);h(creal(r));h(cimag(r)); printf("\n");
  }
  /* CxPow mit w = 0.5+0i gegen cpow */
  for(int i=0;i<10;i++)for(int j=0;j<10;j++){
    if(v[i]==0 && v[j]==0) continue;
    volatile double complex a=CMPLX(v[i],v[j]), w=CMPLX(0.5,0.0);
    double complex r=cpow(a,w);
    printf("pow"); h(v[i]);h(v[j]);h(0.5);h(0.0);h(creal(r));h(cimag(r)); printf("\n");
  }
  return 0;
}
'''

def main():
    ziel = pathlib.Path(__file__).resolve().parent.parent / "tests/data/complex/annexg.kat"
    zeilen = []
    with tempfile.TemporaryDirectory() as d:
        q = pathlib.Path(d) / "a.c"; q.write_text(C)
        subprocess.run(["gcc", "-std=c11", "-O0", "-fno-builtin", "-o", d + "/a", str(q), "-lm"], check=True)
        zeilen += subprocess.run([d + "/a"], check=True, capture_output=True, text=True).stdout.split("\n")[:-1]
    achse = [0.0, -0.0, 0.5, -0.5, 1.0, -1.0, 2.0, -2.0, 1e-8, -100.0]
    fn = {"sqrt": cmath.sqrt, "log": cmath.log, "log10": cmath.log10,
          "log2": lambda z: complex(cmath.log(z).real / math.log(2), cmath.log(z).imag / math.log(2)),
          "asin": cmath.asin, "acos": cmath.acos, "atan": cmath.atan,
          "asinh": cmath.asinh, "acosh": cmath.acosh, "atanh": cmath.atanh}
    for name, f in fn.items():
        for x, y in itertools.product(achse, achse):
            try: r = f(complex(x, y))
            except (ValueError, OverflowError, ZeroDivisionError): continue
            zeilen.append(f"{name} {b(x)} {b(y)} {b(0.0)} {b(0.0)} {b(r.real)} {b(r.imag)}")
    ziel.write_text("\n".join(zeilen) + "\n")
    print(len(zeilen), "Faelle")

if __name__ == "__main__":
    main()
