# Genauigkeit der libm

Erzeugt aus der Messung `tests/libm_ulp_test.lyx` (Stand 2026-12-14, x86-64,
#2899/#2900). Angegeben ist der groesste Abstand in ULP vom **korrekt
gerundeten** Ergebnis auf dem geprueften Gitter (`tools/libm_ulp.py`, Sollwerte
mpmath). Das ist eine Messung auf diesem Gitter, keine Zusage "korrekt
gerundet" fuer alle Argumente. Der Test wird rot, sobald eine Funktion ihre
Schranke ueberschreitet (`tests/data/libm/schranken.txt`).

**Massgeblich ist `std.libm`.** `std.math` (`SinF64`, ...) und `std.mathx`
(`MxSin`, ...) leiten dorthin und liefern bitgleiche Ergebnisse; der Test prueft
auch das.

| Funktion | Namen | max. ULP | Stuetzstellen |
|---|---|---|---|
| sin | `MxSin, SinF64` | 1 | 288 |
| cos | `MxCos, CosF64` | 1 | 288 |
| tan | `MxTan, TanF64` | 2 | 288 |
| exp | `MxExp, ExpF64` | 1 | 220 |
| log | `MxLog, LogF64` | 1 | 228 |
| log2 | `MxLog2, Log2F64` | 1 | 228 |
| log10 | `MxLog10, Log10F64` | 2 | 226 |
| atan | `MxAtan, AtanF64` | 1 | 191 |
| asin | `AsinF64` | 1 | 136 |
| acos | `AcosF64` | 1 | 136 |
| sqrt | `SqrtF64` | 0 | 233 |
| exp2 | `MxExp2` | 1 | 108 |
| exp10 | `MxExp10` | 1 | 108 |
| expm1 | `MxExpm1` | 1 | 180 |
| log1p | `MxLog1p` | 1 | 188 |
| cbrt | `MxCbrt` | 1 | 122 |
| sinh | `MxSinh` | 1 | 180 |
| cosh | `MxCosh` | 1 | 180 |
| tanh | `MxTanh` | 1 | 180 |
| asinh | `MxAsinh` | 2 | 220 |
| acosh | `MxAcosh` | 1 | 86 |
| atanh | `MxAtanh` | 2 | 109 |
| atan2 | `MxAtan2, Atan2F64` | 1 | 204 |
| pow | `MxPow, PowF64` | 1 | 206 |

## Gitter

Je Funktion: normaler Bereich (Zufallsstuetzstellen, fester Startwert),
Raender des Definitionsbereichs (`log` nahe 1, `asin` nahe +-1, `exp` nahe
Ueberlauf und Unterlauf), Sonderwerte (+-0, +-Inf, NaN, kleinstes Subnormal).
Bei `sin`/`cos`/`tan` zusaetzlich jede Dekade von 1e9 bis 1e18, zufaellige
Argumente bis 1e308, Vielfache von pi/2 und der schwerste bekannte
Ausloeschungsfall.

## Nicht belegt

Andere Ziele als x86-64 (dieselbe Rechnung, aber nicht gemessen) und die in
der Tabelle nicht genannten Funktionen.
