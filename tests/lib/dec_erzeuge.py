#!/usr/bin/env python3
# tests/lib/dec_erzeuge.py — #3695: erzeugt die Programme zu dec_regression_test.sh.
# Die Orakel stehen IM Erzeugnis und rechnen zur Laufzeit (raw >= k bzw. std.rat),
# nicht mit lyxc.
#   raster <aus.lyx> [profil [ohne]]   2001 Stellen `degrees(raw) >= k/10`, je ein eigenes Literal
#   geraet <aus.lyx>   Raster je Profil und weite Grenzen in einem Programm (LyxOS)
#   formen <aus.lyx>   Grenzfaelle und Umformungen: Steigung, Nenner, Offset, sechs Operatoren
import sys

KOPF = """import std.io;
import std.rat;
type Raw = int64 range -1000..1000;
"""

P53 = "mode: precision, bits: 53"

def fn(name, ausdruck, profil=P53):
    return ("@accuracy(abs: 0.000001, rel: 0.0)\n@numeric(%s)\n"
            "fn %s(raw: Raw): f64 { var x: num := raw as num; return (%s) as f64; }\n" % (profil, name, ausdruck))

def dez(k, stellen=1):
    s = "-" if k < 0 else ""
    return "%s%d.%0*d" % (s, abs(k) // 10 ** stellen, stellen, abs(k) % 10 ** stellen)

def raster(aus, profil=P53, markiert=True):
    q = [KOPF, fn("degrees", "x / 10", profil)]
    for i, k in enumerate(range(-1000, 1001)):
        q.append("fn s%d(raw: Raw): int64 { %sif (degrees(raw) >= %s) { return 1; } return 0; }\n" % (i, "@decision(exact) " if markiert else "", dez(k)))
    for g in range(0, 2001, 100):
        q.append("fn g%d(raw: Raw): int64 {\n  var f: int64 := 0;\n" % (g // 100))
        for i in range(g, min(g + 100, 2001)):
            q.append("  if (s%d(raw) != ((raw >= %d) as int64)) { f := f + 1; }\n" % (i, i - 1000))
        q.append("  return f;\n}\n")
    q.append("fn main(): int64 {\n  var falsch: int64 := 0; var n: int64 := 0; var v: int64 := -1000;\n"
             "  while (v <= 1000) {\n    var raw: Raw := v;\n")
    for g in range(21):
        q.append("    falsch := falsch + g%d(raw);\n" % g)
    q.append("    n := n + 2001; v := v + 1;\n  }\n  PrintInt(n); PrintStr(\" \"c); PrintInt(falsch);\n  return 0;\n}\n")
    open(aus, "w").write("".join(q))

# Ein Programm fuer EINEN Boot auf dem Geraet: das Raster je Profil und die
# weiten Grenzen (dec_weit.lyx), jede Zeile mit Marke.
def geraet(aus):
    import os
    profile = [P53, "mode: adaptive, bits: 24, max_bits: 53", "mode: fixed, width: 32, frac: 19"]
    q = [KOPF]
    for n, p in enumerate(profile):
        q.append(fn("degrees%d" % n, "x / 10", p))
        for i, k in enumerate(range(-1000, 1001)):
            q.append("fn s%d_%d(raw: Raw): int64 { @decision(exact) if (degrees%d(raw) >= %s) { return 1; } return 0; }\n" % (n, i, n, dez(k)))
        for g in range(21):
            q.append("fn g%d_%d(raw: Raw): int64 {\n  var f: int64 := 0;\n" % (n, g))
            for i in range(g * 100, min(g * 100 + 100, 2001)):
                q.append("  if (s%d_%d(raw) != ((raw >= %d) as int64)) { f := f + 1; }\n" % (n, i, i - 1000))
            q.append("  return f;\n}\n")
    w = open(os.path.join(os.path.dirname(__file__), "dec_weit.lyx")).read()
    q.append(w.replace("import std.io;\n", "").replace("fn main(): int64 {", "fn weit(): int64 {"))
    # Grad 2 (#3703): quad(raw) = raw*raw/10, je Operator und Schwelle.
    q.append("@accuracy(abs: 0.000001, rel: 0.000001)\n@numeric(%s)\nfn quad(raw: Raw): f64 { var x: num := raw as num; return (x * x / 10) as f64; }\n" % P53)
    quad = []
    for o in OPS:
        for text, p in (("4.9", 49), ("0.0", 0), ("-1.5", -15), ("20.3", 203), ("100000.0", 1000000)):
            m = len(quad); quad.append(m)
            q.append("fn q%d(): int64 {\n  var v: int64 := -1000; var f: int64 := 0;\n  while (v <= 1000) {\n    var raw: Raw := v; var m: bool := false;\n"
                     "    @decision(exact) if (quad(raw) %s %s) { m := true; }\n    if (m != (v * v %s %d)) { f := f + 1; }\n    v := v + 1;\n  }\n  return f;\n}\n" % (m, o, text, o, p))
    q.append("fn main(): int64 {\n  PrintStr(\"DEC-START\\n\"c);\n")
    for n in range(len(profile)):
        q.append("  var falsch%d: int64 := 0; var n%d: int64 := 0; var v%d: int64 := -1000;\n"
                 "  while (v%d <= 1000) {\n    var raw: Raw := v%d;\n" % (n, n, n, n, n))
        for g in range(21):
            q.append("    falsch%d := falsch%d + g%d_%d(raw);\n" % (n, n, n, g))
        q.append("    n%d := n%d + 2001; v%d := v%d + 1;\n  }\n"
                 "  PrintStr(\"DEC-RASTER%d \"c); PrintInt(n%d); PrintStr(\" \"c); PrintInt(falsch%d); PrintStr(\"\\n\"c);\n" % (n, n, n, n, n, n, n))
    q.append("  var qf: int64 := 0;\n")
    for m in quad:
        q.append("  qf := qf + q%d();\n" % m)
    q.append("  PrintStr(\"DEC-QUAD 30 \"c); PrintInt(qf); PrintStr(\"\\n\"c);\n")
    q.append("  PrintStr(\"DEC-WEIT \"c); weit(); PrintStr(\"\\n\"c);\n  PrintStr(\"DEC-ENDE\\n\"c);\n  return 0;\n}\n")
    open(aus, "w").write("".join(q))

OPS = [">=", ">", "<=", "<", "==", "!="]

def formen(aus):
    # (a, b, d, Ausdruck): Y = (a*x + b) / d
    F = [(1, 0, 10, "x / 10"), (-1, 500, 10, "(500 - x) / 10"), (3, 1, 10, "(x * 3 + 1) / 10"),
         (-7, 3, 70, "(3 - 7 * x) / 70"), (5, -2, 4, "(x * 5 - 2) / 4"), (10, 0, 100, "x * 10 / 100"),
         (-10, 0, 100, "(-x) * 10 / 100"), (1, 0, -10, "x / -10"), (0, 203, 10, "x - x + 20.3"),
         (2, 1, 6, "x / 3 + 1 / 6")]
    # Schwellen als (Text, Zaehler, Nenner)
    T = [(dez(k), k, 10) for k in (-1000, -1, 0, 1, 202, 203, 204, 999, 1000)]
    T += [("20.35", 2035, 100), ("20.300000000000001", 20300000000000001, 10 ** 15),
          ("-20.31", -2031, 100), ("-0", 0, 1), ("100.1", 1001, 10)]
    q = [KOPF]
    for i, f in enumerate(F):
        q.append(fn("f%d" % i, f[3]))
    stellen = []
    for i, (a, b, d, _) in enumerate(F):
        for text, p, tq in T:
            for op in OPS:
                n = len(stellen)
                q.append("fn s%d(raw: Raw): int64 { @decision(exact) if (f%d(raw) %s %s) { return 1; } return 0; }\n" % (n, i, op, text))
                stellen.append((a, b, d, p, tq, op))
    # Orakel: Vorzeichen von Y - t ueber std.rat (int64-Brueche reichen hier).
    q.append("fn vz(a: int64, b: int64, d: int64, p: int64, q: int64, v: int64): int64 {\n"
             "  var z: int64 := a * v + b; var n: int64 := d;\n  if (n < 0) { z := 0 - z; n := 0 - n; }\n"
             "  return RatCmp(RatNew(z, n), RatNew(p, q));\n}\n")
    for g in range(0, len(stellen), 60):
        q.append("fn g%d(raw: Raw, v: int64): int64 {\n  var f: int64 := 0; var c: int64 := 0;\n" % (g // 60))
        for n in range(g, min(g + 60, len(stellen))):
            a, b, d, p, tq, op = stellen[n]
            q.append("  c := vz(%d, %d, %d, %d, %d, v);\n" % (a, b, d, p, tq))
            q.append("  if (s%d(raw) != ((c %s 0) as int64)) { f := f + 1; if (f < 3) { PrintStr(\"FAIL Stelle %d raw=\"c); PrintInt(v); PrintStrLn(\"\"c); } }\n" % (n, op, n))
        q.append("  return f;\n}\n")
    q.append("fn main(): int64 {\n  var falsch: int64 := 0; var n: int64 := 0; var v: int64 := -1000;\n"
             "  while (v <= 1000) {\n    var raw: Raw := v;\n")
    for g in range((len(stellen) + 59) // 60):
        q.append("    falsch := falsch + g%d(raw, v);\n" % g)
    q.append("    n := n + %d; v := v + 1;\n  }\n  PrintInt(n); PrintStr(\" \"c); PrintInt(falsch);\n  return 0;\n}\n" % len(stellen))
    open(aus, "w").write("".join(q))

if sys.argv[1] == "raster":
    raster(sys.argv[2], *sys.argv[3:4], markiert=sys.argv[4:5] != ["ohne"])
elif sys.argv[1] == "geraet":
    geraet(sys.argv[2])
else:
    formen(sys.argv[2])
