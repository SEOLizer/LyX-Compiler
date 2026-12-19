#!/usr/bin/env python3
"""Erzeuger der erschoepfenden Tests kleiner Wertebereiche (#3506), nur Testhilfe.

Aufruf: erschoepfend.py <ziel> klein|voll
  <ziel>/soll/       Laufzeit- und Konstantenprogramme mit DERSELBEN Erwartung
  <ziel>/vergleich/  Casts nach bool (ebnf.md legt nichts fest): nur Zielvergleich
Jede Ausgabezeile heisst "<op> <typ> <a> <b> <ergebnis>". Laufzeitweg: Werte aus
Funktionsrueckgaben. Konstantenweg: `con r: int64 := a op b;` auf Modulebene --
nur dort rechnet der Uebersetzer selbst (`a / 0` mit `con`-Operanden in einem
Ausdruck bricht erst zur Laufzeit ab). Voll: Laufzeit alle
256x256 Paare, Konstante nur Randzeilen und -spalten (keine 65536
ausgeschriebenen Ausdruecke, #3493).
Gegenprobe: ERSCHOEPF_FALSCH="<op> <typ> <a> <b>" verfaelscht NUR den Konstantenweg.
"""
import os
import sys

ZIEL, VOLL = sys.argv[1], sys.argv[2] == "voll"
OPS = [("add", "+"), ("sub", "-"), ("mul", "*"), ("div", "/"), ("mod", "%"), ("and", "&"), ("or", "|"),
       ("xor", "^"), ("shl", "<<"), ("shr", ">>"), ("rotl", "<<<"), ("rotr", ">>>"), ("eq", "=="),
       ("ne", "!="), ("lt", "<"), ("le", "<="), ("gt", ">"), ("ge", ">=")]
VGL = ("eq", "ne", "lt", "le", "gt", "ge")
RAND = [0, 1, 2, 7, 8, 63, 64, 127, 128, 254, 255]  # Bitmuster
FALSCH = os.environ.get("ERSCHOEPF_FALSCH")


def wert(t, v):
    w = int(t.lstrip("uint"))
    v %= 1 << w
    return v - (1 << w) if t[0] != "u" and v >= 1 << (w - 1) else v


def rechne(op, t, a, b):
    """64-Bit-Slot (ebnf.md "Schmale Ganzzahltypen"): gekuerzt wird erst beim Speichern."""
    n, p = b & 63, a % (1 << 64)
    if op in ("div", "mod"):
        q = abs(a) // abs(b) * (1 if (a < 0) == (b < 0) else -1)
        r = q if op == "div" else a - b * q
    elif op == "shl":
        r = p << n
    elif op == "shr":
        r = a >> n  # vorzeichenlose Werte sind nullerweitert: SHR == SAR
    elif op in ("rotl", "rotr"):
        n = n if op == "rotl" else -n & 63
        r = p << n | p >> (64 - n) % 64
    else:
        r = {"add": a + b, "sub": a - b, "mul": a * b, "and": a & b, "or": a | b, "xor": a ^ b,
             "eq": int(a == b), "ne": int(a != b), "lt": int(a < b), "le": int(a <= b),
             "gt": int(a > b), "ge": int(a >= b), "land": int(bool(a and b)), "lor": int(bool(a or b)),
             "not": int(not a)}[op]
    r %= 1 << 64
    return r - (1 << 64) if r >= 1 << 63 else r


def schreibe(ordner, name, text, erwartet=None):
    d = os.path.join(ZIEL, ordner)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, name + ".lyx"), "w") as f:
        f.write("unit main;\n" + text)
    if erwartet is not None:
        with open(os.path.join(d, name + ".expected"), "w") as f:
            f.write(erwartet)


def lit(t, v):
    if t == "bool":
        return "true" if v else "false"
    return str(v) if v > -(1 << 63) else "0x8000000000000000"


DRUCK = ('fn p(n: pchar, a: int64, b: int64, r: int64) {\n  PrintStr(n); PrintStr(" "); PrintInt(a); PrintStr(" "); '
         'PrintInt(b); PrintStr(" "); PrintInt(r); PrintStr("\\n");\n}\n')


def ausdruck(op, z, x, y):
    if op == "not":
        return f"(!{x}) as int64"
    return f"({x} {z} {y}) as int64" if op in VGL or op in ("land", "lor") else f"{x} {z} {y}"


def paare_von(op, a_menge, b_menge):
    return [(a, b) for a in a_menge for b in b_menge if not (op in ("div", "mod") and b == 0)]


def soll(op, t, paare):
    return "".join(f"{op} {t} {int(a)} {int(b)} {rechne(op, t, int(a), int(b))}\n" for a, b in paare)


def laufzeit(name, op, z, t, a_menge, b_menge):
    def feld(n, vals):
        return f"  var {n}: int64[{len(vals)}];\n" + "".join(f"  {n}[{i}] := {int(v)};\n" for i, v in enumerate(vals))
    hol = (lambda s: f"{s} != 0") if t == "bool" else (lambda s: f"{s} as {t}")
    text = DRUCK + "fn gib(v: int64): int64 { return v; }\nfn main(): int64 {\n" + feld("va", a_menge) + feld("vb", b_menge)
    text += (f"  var i: int64 := 0;\n  while (i < {len(a_menge)}) {{\n    var j: int64 := 0;\n"
             f"    while (j < {len(b_menge)}) {{\n      var ka: int64 := gib(va[i]); var kb: int64 := gib(vb[j]);\n"
             f"      var x: {t} := {hol('ka')}; var y: {t} := {hol('kb')};\n")
    tat = f'      var r: int64 := {ausdruck(op, z, "x", "y")};\n      p("{op} {t}"c, ka, kb, r);\n'
    if op in ("div", "mod"):
        tat = "      if (kb != 0) {\n" + tat + "      }\n"
    text += tat + "      j := j + 1;\n    }\n    i := i + 1;\n  }\n  return 0;\n}\n"
    schreibe("soll", name, text, soll(op, t, paare_von(op, a_menge, b_menge)))


def konstant(name, op, z, t, paare):
    vals = sorted({v for paar in paare for v in paar})
    nr = {v: i for i, v in enumerate(vals)}
    text = "".join(f"con k{i}: {t} := {lit(t, v)};\n" for v, i in nr.items()) + DRUCK
    zeilen = []
    for a, b in paare:
        e = ausdruck(op, z, f"k{nr[a]}", f"k{nr[b]}")
        if f"{op} {t} {int(a)} {int(b)}" == FALSCH:
            e = f"({e}) + 1"
        text += f"con r{len(zeilen)}: int64 := {e};\n"
        zeilen.append(f'  p("{op} {t}"c, {int(a)}, {int(b)}, r{len(zeilen)});\n')
    fns = [f"fn f{i}() {{\n" + "".join(zeilen[i:i + 256]) + "}\n" for i in range(0, len(zeilen), 256)]
    main = "".join(f"  f{i}();\n" for i in range(0, len(zeilen), 256))
    schreibe("soll", name, text + "".join(fns) + f"fn main(): int64 {{\n{main}  return 0;\n}}\n", soll(op, t, paare))


def operator(op, z, t, alle, rand):
    """Ein Operator auf einem Typ: Laufzeit ueber alle x alle, Konstante ueber die Randmengen."""
    for i in range(0, len(alle), 64):
        laufzeit(f"lz_{t}_{op}_{i // 64:02d}", op, z, t, alle[i:i + 64], alle)
    paare = paare_von(op, rand, alle) + [p for p in paare_von(op, alle, rand) if p[0] not in rand]
    for i in range(0, len(paare), 1024):
        konstant(f"ko_{t}_{op}_{i // 1024:02d}", op, z, t, paare[i:i + 1024])


for t in ("int8", "uint8"):
    rand = sorted({wert(t, v) for v in RAND})
    alle = sorted(wert(t, v) for v in range(256)) if VOLL else rand
    for op, z in OPS:
        operator(op, z, t, alle, rand)

# 16 Bit nur als Stichprobe im Langlauf.
if VOLL:
    for t in ("int16", "uint16"):
        probe = sorted({wert(t, v) for v in RAND + [255, 256, 32767, 32768, 65534, 65535, 21845, 43690]})
        for op, z in OPS:
            operator(op, z, t, probe, probe)

for op, z in (("land", "&&"), ("lor", "||"), ("eq", "=="), ("ne", "!="), ("not", "!")):
    paare = paare_von(op, [False, True], [False, True])
    laufzeit(f"lz_bool_{op}", op, z, "bool", [False, True], [False, True])
    konstant(f"ko_bool_{op}", op, z, "bool", paare)

# Casts zwischen uint8, int8, int64, bool.
QUELLEN = {"uint8": list(range(256)), "int8": list(range(-128, 128)), "bool": [False, True],
           "int64": [0, 1, -1, 2, 127, 128, -128, -129, 255, 256, -(1 << 63), (1 << 63) - 1]}
for q, vals in QUELLEN.items():
    for ziel in QUELLEN:
        if ziel == q:
            continue
        kopf = "".join(f"con k{i}: {q} := {lit(q, v)};\n" for i, v in enumerate(vals)) + DRUCK
        feld = f"  var v: int64[{len(vals)}];\n" + "".join(f"  v[{i}] := {lit('int64', int(v))};\n" for i, v in enumerate(vals))
        hol = "ka != 0" if q == "bool" else f"ka as {q}"
        rt = f"fn rt(ka: int64): int64 {{\n  var x: {q} := {hol};\n  var y: {ziel} := x as {ziel};\n  return y as int64;\n}}\n"
        name = f"cast_{q}_{ziel}"
        if ziel != "bool":  # con-Deklaration mit `as bool`: Probe in tests/erschoepfend_test.sh (bool_con)
            kopf += "".join(f"con r{i}: int64 := (k{i} as {ziel}) as int64;\n" for i in range(len(vals)))
        ko = "".join(f"  p(\"cast {q}>{ziel}\"c, {lit('int64', int(v))}, 0, r{i});\n"
                     for i, v in enumerate(vals))
        if ziel != "bool":
            erw = "".join(f"cast {q}>{ziel} {int(v)} 0 {wert(ziel, int(v)) if ziel != 'int64' else int(v)}\n" for v in vals)
            lz = "".join(f"  p(\"cast {q}>{ziel}\"c, v[{i}], 0, rt(v[{i}]));\n" for i in range(len(vals)))
            schreibe("soll", "ko_" + name, kopf + f"fn main(): int64 {{\n{ko}  return 0;\n}}\n", erw)
            schreibe("soll", "lz_" + name, DRUCK + rt + f"fn main(): int64 {{\n{feld}{lz}  return 0;\n}}\n", erw)
        else:  # Wert offen; Orakel: Laufzeit == Konstante, plus Vergleich der Ziele
            tat = "".join(f"  var l{i}: int64 := rt(v[{i}]);\n  var c{i}: int64 := (k{i} as {ziel}) as int64;\n"
                          f"  if (l{i} != c{i}) {{ p(\"ABWEICHUNG lz/con cast {q}>{ziel}\"c, v[{i}], l{i}, c{i}); }}\n"
                          for i in range(len(vals)))
            schreibe("soll", "gl_" + name, kopf + rt + f"fn main(): int64 {{\n{feld}{tat}  return 0;\n}}\n", "")
            lz = "".join(f"  p(\"cast {q}>{ziel}\"c, v[{i}], 0, rt(v[{i}]));\n" for i in range(len(vals)))
            schreibe("vergleich", name, DRUCK + rt + f"fn main(): int64 {{\n{feld}{lz}  return 0;\n}}\n")
