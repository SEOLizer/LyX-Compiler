#!/usr/bin/env python3
"""Sollwerte fuer tests/complex_annexg_test.lyx (#2902, #2903).

Funktionen mit Schnitt: Pythons cmath. Multiplikation und Division: glibc ueber
ein C-Programm (cmath rechnet Unendlichkeiten teils anders). Braucht gcc.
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
