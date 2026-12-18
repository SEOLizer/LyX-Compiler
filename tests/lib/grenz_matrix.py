#!/usr/bin/env python3
"""Erzeuger der Grenzwertmatrix (#3499), nur Testhilfe.

Aufruf: grenz_matrix.py <ziel> [--klein]
  <ziel>/soll/       Programme mit Sollwert (.expected/.stderr/.rc/.flags)
  <ziel>/vergleich/  Programme ohne festgelegtes Verhalten: nur Zielvergleich
  <ziel>/zellen.tsv  jede Zelle: Status (soll|vergleich|fehlt), Name, Grund
Die Sollwerte kommen aus ebnf.md 20.3 und den Zeilen "Schmale Ganzzahltypen"
(Slot 64 Bit, Kuerzung beim Speichern) und "Rechtsshift", nie aus einem Lauf.
Gegenproben: GRENZ_FALSCH=<Zelle> verfaelscht diesen Sollwert,
GRENZ_OHNE=<Zelle> nimmt der Zelle den Sollwert.
"""
import os
import sys

ZIEL = sys.argv[1]
KLEIN = "--klein" in sys.argv
BREITE = {f"{v}int{w}": w for v in ("", "u") for w in (8, 16, 32, 64)}
TYPEN = ["int8", "uint64"] if KLEIN else list(BREITE)
M = 1 << 64
zellen = []


def s64(v):
    v %= M
    return v - M if v >= M // 2 else v


def kuerzen(t, v):
    w = BREITE[t]
    v %= 1 << w
    return v - (1 << w) if t[0] != "u" and v >= 1 << (w - 1) else v


def grenzen(t):
    w = BREITE[t]
    return (0, (1 << w) - 1) if t[0] == "u" else (-(1 << (w - 1)), (1 << (w - 1)) - 1)


def werte(t):
    lo, hi = grenzen(t)
    return [0, 1, -1, lo, hi, hi + 1, lo - 1]


def lit(v):
    return f"0x{v % M:016X}"


def schreibe(ordner, name, text, erwartet=None, rc=0, stderr="", flags=""):
    d = os.path.join(ZIEL, ordner)
    os.makedirs(d, exist_ok=True)
    teile = {"lyx": "unit main;\n" + text}
    if erwartet is not None:
        teile["expected"] = erwartet
    if rc:
        teile["rc"] = f"{rc}\n"
    if stderr:
        teile["stderr"] = stderr
    if flags:
        teile["flags"] = flags + "\n"
    for endung, inhalt in teile.items():
        with open(os.path.join(d, f"{name}.{endung}"), "w") as f:
            f.write(inhalt)


def rechne(op, t, a, b):
    """Ergebnis im 64-Bit-Slot; None = ebnf.md legt nichts fest."""
    if t == "uint64" and op in ("div", "mod", "lt", "le", "gt", "ge"):
        return None
    if op in ("div", "mod"):
        q = abs(a) // abs(b) * (1 if (a < 0) == (b < 0) else -1)
        return s64(q if op == "div" else a - b * q)
    if op in ("shr", "rotr", "shl", "rotl"):
        n, p = b & 63, a % M
        if op == "shl":
            return s64(p << n)
        if op == "shr":
            return s64(p >> n if t[0] == "u" else s64(a) >> n)
        if op == "rotr":
            n = -n & 63
        return s64(p << n | p >> (64 - n) % 64)
    return s64({"add": lambda: a + b, "sub": lambda: a - b, "mul": lambda: a * b,
                "and": lambda: a & b, "or": lambda: a | b, "xor": lambda: a ^ b,
                "eq": lambda: int(a == b), "ne": lambda: int(a != b),
                "lt": lambda: int(a < b), "le": lambda: int(a <= b),
                "gt": lambda: int(a > b), "ge": lambda: int(a >= b)}[op]())


ZEICHEN = {"add": "+", "sub": "-", "mul": "*", "div": "/", "mod": "%", "and": "&", "or": "|",
           "xor": "^", "shl": "<<", "shr": ">>", "rotl": "<<<", "rotr": ">>>", "eq": "==",
           "ne": "!=", "lt": "<", "le": "<=", "gt": ">", "ge": ">="}
VERGLEICHE = ("eq", "ne", "lt", "le", "gt", "ge")
SCHIEBEN = ("shl", "shr", "rotl", "rotr")
WEITEN = [0, 1, 63, 64, 65, -1]


def zeile(name, werte_):
    return f"{name} {' '.join(str(w) for w in werte_)}\n"


def melden(name, r):
    """Zelle eintragen; liefert den (ggf. verfaelschten) Sollwert oder None."""
    if name == os.environ.get("GRENZ_OHNE"):
        r = None
    zellen.append(("vergleich" if r is None else "soll", name,
                   "" if r is not None else "ebnf.md legt nichts fest"))
    if r is not None and name == os.environ.get("GRENZ_FALSCH"):
        r = [r[0] + 1] + r[1:]
    return r


def liste(name, vals):
    return f"  var {name}: int64[{len(vals)}];\n" + "".join(
        f"  {name}[{i}] := {lit(v)};\n" for i, v in enumerate(vals))


def operatoren(t):
    """Je Operator eine Funktion; Zellen ohne Sollwert gehen ins Vergleichsprogramm."""
    vals = werte(t)
    teile = {"soll": ["", "", ""], "vergleich": ["", "", ""]}  # Funktionen, main, expected
    for op, z in ZEICHEN.items():
        rechts = WEITEN if op in SCHIEBEN else vals
        rt = "int64" if op in SCHIEBEN else t
        for art in teile:
            paare = []
            for i, va in enumerate(vals):
                for j, vb in enumerate(rechts):
                    a, b = kuerzen(t, va), vb if op in SCHIEBEN else kuerzen(t, vb)
                    name = f"{t}.{op}.{i}.{j}"
                    if op in ("div", "mod") and (b == 0 or (b == -1 and a == -(1 << 63))):
                        continue  # Abbruchfaelle: eigene Programme
                    r = rechne(op, t, a, b)
                    if (art == "soll") != (r is not None and name != os.environ.get("GRENZ_OHNE")):
                        continue
                    aus = [r if r is not None else 0]
                    if r is not None and op not in VERGLEICHE:
                        aus.append(s64(kuerzen(t, r)))  # nach dem Speichern in T
                    aus = melden(name, aus if r is not None else None)
                    paare.append((i, j))
                    if aus is not None:
                        teile[art][2] += zeile(name, aus)
            if not paare:
                continue
            ausdruck = f"x {z} y"
            if op in VERGLEICHE:
                ausdruck = f"({ausdruck}) as int64"
            rumpf = f"  var x: {t} := a as {t};\n  var y: {rt} := b as {rt};\n  var r: int64 := {ausdruck};\n"
            rumpf += f'  PrintStr(n); PrintStr(" "); PrintInt(r);\n'
            if op not in VERGLEICHE:
                rumpf += f'  var s: {t} := x {z} y;\n  var k: int64 := s;\n  PrintStr(" "); PrintInt(k);\n'
            teile[art][0] += f'fn f_{op}(n: pchar, a: int64, b: int64) {{\n{rumpf}  PrintStr("\\n");\n}}\n'
            teile[art][1] += f"  g_{op}();\n"
            teile[art][0] += (f"fn g_{op}() {{\n" + liste("v", vals) + liste("w", rechts) +
                              "".join(f'  f_{op}("{t}.{op}.{i}.{j}"c, v[{i}], w[{j}]);\n' for i, j in paare) + "}\n")
    for art, (fns, main, soll) in teile.items():
        if main:
            schreibe(art, f"op_{t}", fns + f"fn main(): int64 {{\n{main}  return 0;\n}}\n",
                     soll if art == "soll" else None)


def casts(t):
    """Von t in jeden Ganzzahltyp und bool; Werte: Grenzen der Quelle und des Ziels."""
    quelle = {kuerzen(t, v) for v in werte(t)}
    text, soll, v_text = "", "", ""
    for n, ziel in enumerate(list(BREITE) + ["bool"]):
        vals = sorted(quelle | ({kuerzen(t, v) for v in werte(ziel)} if ziel != "bool" else {2}))
        rumpf = ""
        namen = []
        for i, v in enumerate(vals):
            name = f"cast.{t}.{ziel}.{i}"
            r = None if ziel == "bool" else [s64(kuerzen(ziel, v))]
            r = melden(name, r)
            namen.append((name, i, r))
        for art in ("soll", "vergleich"):
            aufrufe = "".join(f'  c{n}("{name}"c, v[{i}]);\n' for name, i, r in namen if (r is None) == (art == "vergleich"))
            if not aufrufe:
                continue
            f = (f"fn c{n}(n: pchar, a: int64) {{\n  var x: {t} := a as {t};\n  var y: {ziel} := x as {ziel};\n"
                 f'  var k: int64 := y as int64;\n  PrintStr(n); PrintStr(" "); PrintInt(k); PrintStr("\\n");\n}}\n'
                 f"fn d{n}() {{\n" + liste("v", vals) + aufrufe + "}\n")
            if art == "soll":
                text += f
                soll += "".join(zeile(name, r) for name, i, r in namen if r is not None)
            else:
                v_text += f
    for art, fns, e in (("soll", text, soll), ("vergleich", v_text, None)):
        if fns:
            main = "".join(f"  d{n}();\n" for n in range(len(BREITE) + 1) if f"fn d{n}()" in fns)
            schreibe(art, f"cast_{t}", fns + f"fn main(): int64 {{\n{main}  return 0;\n}}\n", e)


def abbrueche(t):
    faelle = [("null", 1, 0)]
    if t == "int64":
        faelle.append(("min", -(1 << 63), -1))
    for fall, a, b in faelle:
        for op in ("div", "mod"):
            for rtc in (False, True):
                name = f"{op}_{fall}_{t}" + ("_rtc" if rtc else "")
                text = (f"fn f(x: {t}, y: {t}): int64 {{ var r: int64 := x {ZEICHEN[op]} y; return r; }}\n"
                        f"fn w(v: int64): {t} {{ return v as {t}; }}\n"
                        f'fn main(): int64 {{\n  PrintStr("vor\\n");\n  PrintInt(f(w({lit(a)}), w({lit(b)})));\n  return 0;\n}}\n')
                melden(name, [0])
                # 20.3 nennt fuer Modulo "division by zero"; Compiler und tests/differenz/rtc_mod_null
                # melden "modulo by zero" (Wortlaut in ebnf.md ungenau).
                null = "modulo" if op == "mod" else "division"
                meldung = "" if not rtc else (f"{null} by zero\n" if fall == "null" else "lyxc: division overflow\n")
                schreibe("soll", name, text, "vor\n", 1 if rtc else 136, meldung, "--runtime-checks" if rtc else "")


def felder(t):
    for art, n in (("fest", 1), ("fest", 4), ("dyn", 0), ("dyn", 1), ("dyn", 4)):
        kopf = "fn w(v: int64): int64 { return v; }\n"
        if art == "fest":
            anlegen = f"  var a: {t}[{n}];\n" + "".join(f"  a[{i}] := {10 + i};\n" for i in range(n))
        else:
            anlegen = f"  var a: array<{t}> := [];\n" + "".join(f"  push(a, {10 + i});\n" for i in range(n))
        for rtc in (False, True):  # gueltige Indizes 0 und Laenge-1
            if not n:
                continue
            name = f"feld_{art}{n}_{t}_gueltig" + ("_rtc" if rtc else "")
            text, soll = anlegen, ""
            for k, i in enumerate(sorted({0, n - 1})):
                text += f"  var r{k}: int64 := a[w({i})];\n  PrintInt(r{k}); PrintStr(\"\\n\");\n"
                text += f"  a[w({i})] := {20 + i};\n  var s{k}: int64 := a[w({i})];\n  PrintInt(s{k}); PrintStr(\"\\n\");\n"
                soll += f"{10 + i}\n{20 + i}\n"
                melden(f"{name}.{i}", [0])
            schreibe("soll", name, kopf + f"fn main(): int64 {{\n{text}  return 0;\n}}\n", soll,
                     flags="--runtime-checks" if rtc else "")
        for wort, i in (("minus1", -1), ("laenge", n), ("laenge1", n + 1)):
            for zugriff in ("lesen", "schreiben"):
                name = f"feld_{art}{n}_{t}_{zugriff}_{wort}"
                tat = (f"  var r: int64 := a[w(0 - {-i})];\n" if i < 0 else f"  var r: int64 := a[w({i})];\n") + "  PrintInt(r);\n"
                if zugriff == "schreiben":
                    tat = f"  a[w(0 - {-i})] := 1;\n" if i < 0 else f"  a[w({i})] := 1;\n"
                melden(name + "_rtc", [0])
                zellen.append(("fehlt", name, "ohne Pruefung undefiniert (ebnf.md 20.3)"))
                schreibe("soll", name + "_rtc", kopf + f'fn main(): int64 {{\n{anlegen}  PrintStr("vor\\n");\n{tat}  PrintStr("nach\\n");\n  return 0;\n}}\n',
                         "vor\n", 1, "index out of bounds\n", "--runtime-checks")


def gleitkomma(t):
    """f32/f64: ebnf.md legt nichts fest, also nur Zielvergleich."""
    namen = ["pnull", "nnull", "nan", "inf", "ninf", "sub", "eins", "m15", "knapp_i32", "ueber_i32", "knapp_i64", "ueber_i64"]
    roh = ["0.0", "d(1.0, d(0.0 - 1.0, 0.0))", "d(0.0, 0.0)", "d(1.0, 0.0)", "d(0.0 - 1.0, 0.0)",
           "d(d(1.0, 1.0e19), 1.0e19)" if t == "f32" else "d(d(1.0, 1.0e300), 1.0e20)", "1.0", "0.0 - 1.5",
           "2147483520.0", "2147483648.0", "9223372036854774784.0", "9223372036854775808.0"]
    fns = "fn d(a: f64, b: f64): f64 { return a / b; }\n"
    main = f"  var v: {t}[{len(roh)}];\n" + "".join(f"  v[{i}] := ({r}) as {t};\n" for i, r in enumerate(roh))
    # Vorzeichen der Null und Subnormale druckt PrintFloat nicht: ueber Rechnung sichtbar machen.
    fns += (f"fn zeig(x: {t}) {{\n  var z: f64 := x as f64;\n  var k: int64 := 0;\n"
            "  if (z == z) { k := k + 1; }\n  if (z != 0.0) { k := k + 2; }\n  if (d(1.0, z) > 0.0) { k := k + 4; }\n"
            "  if (z * 1.0e300 > 1.0e-100) { k := k + 8; }\n"
            '  PrintStr(" "); PrintInt(k); PrintStr(" "); PrintFloat(z);\n}\n')
    for op, z in [("add", "+"), ("sub", "-"), ("mul", "*"), ("div", "/")] + [(o, ZEICHEN[o]) for o in VERGLEICHE]:
        if op in VERGLEICHE:
            tat = f'  var k: int64 := 0;\n  if (x {z} y) {{ k := 1; }}\n  PrintStr(" "); PrintInt(k);\n'
        else:
            tat = f"  var r: {t} := x {z} y;\n  zeig(r);\n"
        fns += f"fn f_{op}(n: pchar, x: {t}, y: {t}) {{\n  PrintStr(n);\n{tat}  PrintStr(\"\\n\");\n}}\n"
        fns += f"fn g_{op}(a: {t}, i: pchar, b: {t}) {{ f_{op}(i, a, b); }}\n"
        for i, a in enumerate(namen):
            for j, b in enumerate(namen):
                name = f"{t}.{op}.{a}.{b}"
                zellen.append(("vergleich", name, "Gleitkomma steht nicht in ebnf.md 20.3"))
                main += f'  f_{op}("{name}"c, v[{i}], v[{j}]);\n'
    for i, a in enumerate(namen):
        for ziel in ("int32", "int64"):
            name = f"cast.{t}.{ziel}.{a}"
            zellen.append(("vergleich", name, "Gleitkomma steht nicht in ebnf.md 20.3"))
            main += f'  var c{i}_{ziel}: {ziel} := v[{i}] as {ziel};\n  var k{i}_{ziel}: int64 := c{i}_{ziel};\n'
            main += f'  PrintStr("{name} "c); PrintInt(k{i}_{ziel}); PrintStr("\\n");\n'
    schreibe("vergleich", f"gleit_{t}", fns + f"fn main(): int64 {{\n{main}  return 0;\n}}\n")


def zeichenketten():
    """Zeichenketten: nicht in 20.3, nur Zielvergleich."""
    faelle = [("leer", '""c'), ("utf8", '"aä€𝄞"c'), ("lang", "l")]
    main = ('  var l: pchar := "0123456789abcdef"c;\n  var n: int64 := 0;\n'
            "  while (n < 12) { l := StrConcat(l, l); n := n + 1; }\n")
    for i, (wort, ausdruck) in enumerate(faelle):
        main += (f"  var s{i}: pchar := {ausdruck};\n  var n{i}: int64 := StrLength(s{i});\n"
                 f'  PrintStr("str.len.{wort} "c); PrintInt(n{i}); PrintStr("\\n");\n')
        main += (f"  var q{i}: int64 := 0; var i{i}: int64 := 0;\n  while (i{i} < n{i}) {{ q{i} := q{i} * 31 + StrCharAt(s{i}, i{i}); i{i} := i{i} + 1; }}\n"
                 f'  PrintStr("str.inhalt.{wort} "c); PrintInt(q{i}); PrintStr("\\n");\n')
        main += (f"  var t{i}: pchar := StrConcat(s{i}, s{i});\n  var m{i}: int64 := StrLength(t{i});\n"
                 f'  PrintStr("str.concat.{wort} "c); PrintInt(m{i}); PrintStr("\\n");\n')
        for op in ("len", "inhalt", "concat"):
            zellen.append(("vergleich", f"str.{op}.{wort}", "Zeichenketten stehen nicht in ebnf.md 20.3"))
    schreibe("vergleich", "zeichenketten", f"fn main(): int64 {{\n{main}  return 0;\n}}\n")


for t in TYPEN:
    operatoren(t)
    casts(t)
    abbrueche(t)
for t in (["int64"] if KLEIN else ["int8", "int64"]):
    felder(t)
for t in (["f64"] if KLEIN else ["f32", "f64"]):
    gleitkomma(t)
zeichenketten()
zellen.append(("fehlt", "con.div_null", "Uebersetzungsfehler: kein Laufprogramm moeglich"))
zellen.append(("fehlt", "con.min_durch_minus1", "Uebersetzungsfehler: kein Laufprogramm moeglich"))
with open(os.path.join(ZIEL, "zellen.tsv"), "w") as f:
    f.writelines("\t".join(z) + "\n" for z in zellen)
