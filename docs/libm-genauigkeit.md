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
| log | `MxLog, LogF64` | 1 | 229 |
| log2 | `MxLog2, Log2F64` | 1 | 232 |
| log10 | `MxLog10, Log10F64` | 2 | 229 |
| atan | `MxAtan, AtanF64` | 1 | 191 |
| asin | `AsinF64` | 1 | 140 |
| acos | `AcosF64` | 1 | 140 |
| sqrt | `SqrtF64` | 0 | 237 |
| exp2 | `MxExp2` | 1 | 2209 |
| exp10 | `MxExp10` | 1 | 156 |
| expm1 | `MxExpm1` | 1 | 183 |
| log1p | `MxLog1p` | 1 | 193 |
| cbrt | `MxCbrt` | 1 | 125 |
| sinh | `MxSinh` | 1 | 183 |
| cosh | `MxCosh` | 1 | 183 |
| tanh | `MxTanh` | 1 | 183 |
| asinh | `MxAsinh` | 2 | 223 |
| acosh | `MxAcosh` | 1 | 90 |
| atanh | `MxAtanh` | 2 | 115 |
| atan2 | `MxAtan2, Atan2F64` | 1 | 205 |
| pow | `MxPow, PowF64` | 1 | 1247 |

## Gitter

Ganzzahlige Potenzen (`pow` mit kleiner ganzer Basis, `exp2`, `exp10`) sind
zusaetzlich mit Schranke 0 festgeschrieben.

Je Funktion: normaler Bereich (Zufallsstuetzstellen, fester Startwert),
Raender des Definitionsbereichs (`log` nahe 1, `asin` nahe +-1, `exp` nahe
Ueberlauf und Unterlauf), Sonderwerte (+-0, +-Inf, NaN, kleinstes Subnormal).
Bei `sin`/`cos`/`tan` zusaetzlich jede Dekade von 1e9 bis 1e18, zufaellige
Argumente bis 1e308, Vielfache von pi/2 und der schwerste bekannte
Ausloeschungsfall.

## Weitere Ziele

Am 2026-12-14 lief dasselbe Gitter (7777 Faelle, gleiche Schranken) unter
`qemu-aarch64` und `qemu-riscv64` ohne Abweichung. In der CI laeuft nur x86-64.

## Nicht belegt

Weitere Ziele (arm-cm4, wasm32, Windows, macOS, lyxos) und die in der Tabelle
nicht genannten Funktionen.

Am schwersten Ausloeschungsfall (`x = 5.319372648326541e255`) weicht glibc bei
`cos` um 8 und bei `tan` um 14 ULP vom Sollwert ab; an allen anderen
Stuetzstellen stimmen glibc und mpmath bitgenau ueberein.
