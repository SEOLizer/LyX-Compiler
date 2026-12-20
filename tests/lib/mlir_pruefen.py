#!/usr/bin/env python3
# tests/lib/mlir_pruefen.py — #2791: Prueft eine von lyxc erzeugte .mlir-Datei.
#
# WOZU DIESE ZWEITE UMSETZUNG. Der Nachweis am Erzeugnis waere sonst ein
# Snapshot-Vergleich: er sagt "der Text hat sich nicht geaendert", nicht "der
# Text ist richtig". `stablehlo-opt --verify` gibt es in diesem Baum nicht
# (kein MLIR/LLVM, siehe #2791), ein TPU-Geraet auch nicht. Dieses Script ist
# deshalb eine UNABHAENGIGE Formrechnung in einer anderen Sprache: es liest
# die Operanden- und Ergebnistypen aus dem Text, rechnet die Ergebnisform aus
# der StableHLO-Spezifikation selbst nach und vergleicht. Stimmen Emitter und
# Script ueberein, haben zwei getrennte Rechnungen dasselbe ergeben.
#
# GEPRUEFT WIRD:
#   1. Jeder SSA-Name wird genau EINMAL definiert (MLIR verlangt das; die
#      Rumpfregion von stablehlo.reduce ist nicht IsolatedFromAbove, ein
#      zweiter %ra waere dort ungueltig).
#   2. Jeder benutzte Name ist VORHER definiert.
#   3. Der angeschriebene Operandentyp stimmt mit dem Ergebnistyp der
#      definierenden Stelle ueberein.
#   4. Die Ergebnisform jeder Operation stimmt mit der unabhaengigen
#      Nachrechnung ueberein (dot_general, broadcast_in_dim, transpose,
#      reshape, reduce, convert, elementwise, constant).
#   5. Der Rueckgabetyp von func.return ist der deklarierte Rueckgabetyp.
#   6. #2805: func.call nennt eine VORHER definierte Funktion, und Argument-
#      und Ergebnistypen stimmen mit deren Signatur ueberein. SSA-Namen gelten
#      je Funktion.
#
# NICHT GEPRUEFT: dass libtpu oder ein CPU-PJRT-Plugin den Text annimmt. Das
# bleibt am Geraet zu messen und ist in #2791 als offen benannt.
import re
import sys

ELEM = ("bf16", "f32", "i8", "i32")


def typ_lesen(t):
    """tensor<8x128xf32> -> ((8,128), 'f32'); tensor<f32> -> ((), 'f32')."""
    m = re.fullmatch(r"tensor<([^>]*)>", t.strip())
    if not m:
        raise ValueError("kein Tensortyp: %r" % t)
    inner = m.group(1)
    teile = inner.split("x")
    elem = teile[-1]
    if elem not in ELEM:
        raise ValueError("unbekannter Elementtyp in %r" % t)
    dims = []
    for d in teile[:-1]:
        if not re.fullmatch(r"[1-9][0-9]*", d):
            raise ValueError("keine statische Dimension in %r" % t)
        dims.append(int(d))
    return (tuple(dims), elem)


def typ_text(form):
    dims, elem = form
    return "tensor<" + "".join("%dx" % d for d in dims) + elem + ">"


ELEMENTWEISE_ZWEI = {
    "stablehlo.add", "stablehlo.subtract", "stablehlo.multiply",
    "stablehlo.divide", "stablehlo.maximum", "stablehlo.minimum",
}
ELEMENTWEISE_EINS = {
    "stablehlo.exponential", "stablehlo.tanh", "stablehlo.logistic",
    "stablehlo.sqrt", "stablehlo.rsqrt", "stablehlo.abs", "stablehlo.negate",
}
NUR_FLIESS = {
    "stablehlo.exponential", "stablehlo.tanh", "stablehlo.logistic",
    "stablehlo.sqrt", "stablehlo.rsqrt",
}


def erwartete_form(op, operanden, attrs, zeile):
    """Ergebnisform aus Operandenformen und Attributen, nach Spezifikation."""
    if op in ELEMENTWEISE_ZWEI:
        if len(operanden) != 2:
            raise ValueError("%s mit %d Operanden" % (op, len(operanden)))
        if operanden[0] != operanden[1]:
            raise ValueError("%s: Operandenformen verschieden" % op)
        return operanden[0]
    if op in ELEMENTWEISE_EINS:
        if len(operanden) != 1:
            raise ValueError("%s mit %d Operanden" % (op, len(operanden)))
        if op in NUR_FLIESS and operanden[0][1] not in ("bf16", "f32"):
            raise ValueError("%s auf Ganzzahltyp" % op)
        return operanden[0]
    if op == "stablehlo.dot_general":
        (ad, ae), (bd, be) = operanden
        if len(ad) != 2 or len(bd) != 2:
            raise ValueError("dot_general: nicht Rang 2")
        if ae != be:
            raise ValueError("dot_general: Elementtypen verschieden")
        lc = attrs["lhs_contracting_dimensions"]
        rc = attrs["rhs_contracting_dimensions"]
        if lc != [1] or rc != [0]:
            raise ValueError("dot_general: unerwartete contracting dims %r/%r" % (lc, rc))
        if ad[1] != bd[0]:
            raise ValueError("dot_general: innere Dimensionen passen nicht")
        return ((ad[0], bd[1]), ae)
    if op == "stablehlo.transpose":
        (ad, ae), = operanden
        perm = attrs["permutation"]
        if sorted(perm) != list(range(len(ad))):
            raise ValueError("transpose: %r ist keine Permutation von Rang %d" % (perm, len(ad)))
        return (tuple(ad[p] for p in perm), ae)
    if op == "stablehlo.reshape":
        (ad, ae), = operanden
        return None, ae   # Zielform steht nur im Ergebnistyp; Elementzahl prueft der Aufrufer
    if op == "stablehlo.broadcast_in_dim":
        (ad, ae), = operanden
        bd = attrs["broadcast_dimensions"]
        if len(bd) != len(ad):
            raise ValueError("broadcast_in_dim: %d Achsen fuer Rang %d" % (len(bd), len(ad)))
        return None, ae
    if op == "stablehlo.convert":
        (ad, _), = operanden
        return ad, None
    if op == "stablehlo.constant":
        return None, None
    if op == "stablehlo.reduce":
        (ad, ae), (sd, se) = operanden
        if sd != ():
            raise ValueError("reduce: Anfangswert ist kein Skalar")
        if ae != se:
            raise ValueError("reduce: Elementtypen verschieden")
        dims = attrs["dimensions"]
        if len(dims) != 1:
            raise ValueError("reduce: nur eine Achse enthalten")
        ax = dims[0]
        if ax < 0 or ax >= len(ad):
            raise ValueError("reduce: Achse %d ausserhalb Rang %d" % (ax, len(ad)))
        return (tuple(d for i, d in enumerate(ad) if i != ax), ae)
    raise ValueError("unbekannte Operation %s (Zeile %d)" % (op, zeile))


def attrs_lesen(text):
    a = {}
    for name, liste in re.findall(r"(\w+) = array<i64:\s*([^>]*)>", text):
        a[name] = [int(x) for x in liste.split(",") if x.strip()]
    for name, liste in re.findall(r"(\w+_dimensions) = \[([^\]]*)\]", text):
        a[name] = [int(x) for x in liste.split(",") if x.strip()]
    return a


def pruefe(pfad):
    fehler = []
    typen = {}          # SSA-Name -> Form
    zeilen = open(pfad, encoding="utf-8").read().split("\n")
    ret_typ = None
    signaturen = {}     # Funktion -> (Parameterformen, Rueckgabeform); erst NACH ihrem Ende
    offen_fn = None

    for nr, z in enumerate(zeilen, 1):
        s = z.strip()
        if s == "}" and offen_fn is not None and z == "  }":
            signaturen[offen_fn[0]] = offen_fn[1:]
            offen_fn = None
            continue
        if not s or s in ("}", "})"):
            continue
        if s.startswith("module "):
            continue
        m = re.match(r"func\.func (private )?@(\w+)\((.*)\) -> (tensor<[^>]*>) \{$", s)
        if m:
            name = m.group(2)
            if (m.group(1) is None) != (name == "main"):
                fehler.append("Zeile %d: genau main ist der oeffentliche Einsprung" % nr)
            if name in signaturen:
                fehler.append("Zeile %d: Funktion %s doppelt definiert" % (nr, name))
            typen.clear()
            formen = []
            for arg, t in re.findall(r"(%\w+): (tensor<[^>]*>)", m.group(3)):
                if arg in typen:
                    fehler.append("Zeile %d: %s doppelt definiert" % (nr, arg))
                typen[arg] = typ_lesen(t)
                formen.append(typ_lesen(t))
            ret_typ = typ_lesen(m.group(4))
            offen_fn = (name, formen, ret_typ)
            continue
        m = re.match(r'(%\w+) = "func\.call"\((.*?)\) \{callee = @(\w+)\} : \((.*?)\) -> (tensor<[^>]*>)$', s)
        if m:
            name, args, callee, atyp, etyp = m.groups()
            namen = re.findall(r"%\w+", args)
            angeschrieben = [typ_lesen(t) for t in atyp.split(",") if t.strip()]
            if callee not in signaturen:
                fehler.append("Zeile %d: @%s nicht vorher definiert" % (nr, callee))
            elif signaturen[callee] != (angeschrieben, typ_lesen(etyp)):
                fehler.append("Zeile %d: Signatur von @%s passt nicht zum Aufruf" % (nr, callee))
            if [typen.get(n) for n in namen] != angeschrieben:
                fehler.append("Zeile %d: Argumenttypen passen nicht zu den Werten" % nr)
            if name in typen:
                fehler.append("Zeile %d: %s doppelt definiert" % (nr, name))
            typen[name] = typ_lesen(etyp)
            continue
        m = re.match(r"\^bb0\((.*)\):$", s)
        if m:
            for arg, t in re.findall(r"(%\w+): (tensor<[^>]*>)", m.group(1)):
                if arg in typen:
                    fehler.append("Zeile %d: %s doppelt definiert (Region)" % (nr, arg))
                typen[arg] = typ_lesen(t)
            continue
        m = re.match(r'"func\.return"\((%\w+)\) : \((tensor<[^>]*>)\) -> \(\)$', s)
        if m:
            if m.group(1) not in typen:
                fehler.append("Zeile %d: %s nicht definiert" % (nr, m.group(1)))
            elif typen[m.group(1)] != typ_lesen(m.group(2)):
                fehler.append("Zeile %d: Rueckgabetyp am Wert anders als angeschrieben" % nr)
            elif typ_lesen(m.group(2)) != ret_typ:
                fehler.append("Zeile %d: Rueckgabetyp nicht der deklarierte" % nr)
            continue
        m = re.match(r'"stablehlo\.return"\((%\w+)\) : \((tensor<[^>]*>)\) -> \(\)$', s)
        if m:
            if m.group(1) not in typen:
                fehler.append("Zeile %d: %s nicht definiert" % (nr, m.group(1)))
            continue
        # Operation mit Ergebnis
        m = re.match(r'(%\w+) = "([\w.]+)"\((.*?)\)\s*(\(\{)?\s*(\{.*\})?\s*:\s*\((.*?)\)\s*->\s*(tensor<[^>]*>)$', s)
        if m is None:
            m2 = re.match(r'(%\w+) = "([\w.]+)"\((.*?)\) \(\{$', s)
            if m2:
                # stablehlo.reduce: Kopf hier, Typen am Ende der Region
                offen = (m2.group(1), m2.group(2), m2.group(3), nr)
                _REDUCE.append(offen)
                continue
            m3 = re.match(r'\}\) (\{.*\}) : \((.*?)\) -> (tensor<[^>]*>)$', s)
            if m3 and _REDUCE:
                name, op, ops, knr = _REDUCE.pop()
                _pruefe_op(name, op, ops, m3.group(1), m3.group(2), m3.group(3),
                           typen, fehler, nr)
                continue
            fehler.append("Zeile %d: unlesbare Zeile: %s" % (nr, s))
            continue
        _pruefe_op(m.group(1), m.group(2), m.group(3), m.group(5) or "",
                   m.group(6), m.group(7), typen, fehler, nr)

    if "main" not in signaturen:
        fehler.append("kein func.func @main gefunden")
    return fehler


_REDUCE = []


def _pruefe_op(name, op, operandentext, attrtext, typentext, ergtyp,
               typen, fehler, nr):
    if name in typen:
        fehler.append("Zeile %d: %s doppelt definiert" % (nr, name))
        return
    namen = re.findall(r"%\w+", operandentext)
    angeschrieben = [t.strip() for t in typentext.split(",") if t.strip()]
    if len(namen) != len(angeschrieben):
        fehler.append("Zeile %d: %d Operanden, %d Typen" % (nr, len(namen), len(angeschrieben)))
        return
    formen = []
    for n, t in zip(namen, angeschrieben):
        if n not in typen:
            fehler.append("Zeile %d: %s vor seiner Definition benutzt" % (nr, n))
            return
        if typen[n] != typ_lesen(t):
            fehler.append("Zeile %d: angeschriebener Typ %s passt nicht zur Definition %s"
                          % (nr, t, typ_text(typen[n])))
            return
        formen.append(typ_lesen(t))
    erg = typ_lesen(ergtyp)
    try:
        erwartet = erwartete_form(op, formen, attrs_lesen(attrtext), nr)
    except (ValueError, KeyError) as e:
        fehler.append("Zeile %d: %s" % (nr, e))
        typen[name] = erg
        return
    if erwartet is not None:
        edims, eelem = erwartet
        if edims is not None and edims != erg[0]:
            fehler.append("Zeile %d: %s ergibt %r, angeschrieben %r"
                          % (nr, op, edims, erg[0]))
        if eelem is not None and eelem != erg[1]:
            fehler.append("Zeile %d: %s ergibt Elementtyp %s, angeschrieben %s"
                          % (nr, op, eelem, erg[1]))
    # Elementzahl bei reshape/broadcast: der Umfang muss stimmen bzw. wachsen
    if op == "stablehlo.reshape":
        n_in = 1
        for d in formen[0][0]:
            n_in *= d
        n_out = 1
        for d in erg[0]:
            n_out *= d
        if n_in != n_out:
            fehler.append("Zeile %d: reshape veraendert die Elementzahl (%d -> %d)"
                          % (nr, n_in, n_out))
    if op == "stablehlo.broadcast_in_dim":
        bd = attrs_lesen(attrtext).get("broadcast_dimensions", [])
        for k, achse in enumerate(bd):
            if achse < 0 or achse >= len(erg[0]):
                fehler.append("Zeile %d: broadcast_dimensions[%d]=%d ausserhalb des Ergebnisrangs"
                              % (nr, k, achse))
                continue
            din = formen[0][0][k]
            dout = erg[0][achse]
            if din != dout and din != 1:
                fehler.append("Zeile %d: broadcast: Achse %d ist %d, Ziel %d"
                              % (nr, achse, din, dout))
    typen[name] = erg


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Aufruf: mlir_pruefen.py <datei.mlir>", file=sys.stderr)
        sys.exit(2)
    f = pruefe(sys.argv[1])
    for z in f:
        print("MLIR-FEHLER: " + z)
    sys.exit(1 if f else 0)
