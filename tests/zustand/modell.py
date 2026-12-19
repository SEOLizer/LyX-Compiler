#!/usr/bin/env python3
# Referenzmodell zu tests/zustand/zustand.lyx (#3507). Teilt keine Zeile mit der
# Lyx-Seite: fuehrt die gemeldeten Operationen auf Python-Typen aus und
# vergleicht danach jede Zustandszeile.
import sys

def pruefe(zeilen, schritte, saat):
    a, knoten, m, sb, s = [7], [], {}, "", ""
    n = 0  # beurteilte Schritte
    gross = " ".join(["G", "2500"] + [str(i * 3 + saat) for i in range(2500)])
    if zeilen[0] != gross:
        return f"Zeile 1, Struktur G (Wachstum ueber 1024): Ist '{zeilen[0][:120]}'"
    it = iter(enumerate(zeilen[1:], 2))
    for nr, z in it:
        if z == "ENDE":
            break
        teile = z.split(" ")
        op, arg = teile[0], teile[1:]
        if op == "push": a.append(int(arg[0]))
        elif op == "pushn": a.extend(int(arg[1]) + i for i in range(int(arg[0])))
        elif op == "popn":
            for x in arg:
                if not a or a.pop() != int(x): return f"Zeile {nr}: pop liefert {x}"
        elif op == "setze": a[int(arg[0])] = int(arg[1])
        elif op == "kneu": knoten.insert(0, int(arg[0]))
        elif op == "kweg": knoten.pop(0)
        elif op in ("mlies", "mfehlt"):
            k = int(arg[0])
            soll = m.get(k)
            ist = int(arg[1]) if op == "mlies" else None
            if soll != ist: return f"Zeile {nr}: Map[{k}] Soll {soll}, Ist {ist}"
            nr, z = next(it)
            _, k2, v = z.split(" ")
            m[int(k2)] = int(v)
        elif op == "leer": sb, s = "", ""
        elif op == "sapp": sb += arg[0]
        elif op == "schar": sb += chr(int(arg[0]))
        elif op == "sint":
            sb += arg[0]
            s += "xy"
            if len(s) > 40: s = s[3:]
            next(it)  # "kette"
        elif op != "nichts": return f"Zeile {nr}: unbekannte Operation {z!r}"
        soll = [
            " ".join(["A", str(len(a))] + [str(x) for x in a]),
            " ".join(["K", str(len(knoten))] + [str(x) for x in knoten]),
            " ".join(["M", str(len(m))] + [f"{k}:{m[k]}" for k in sorted(m)]),
            f"B {len(sb)} {sb}",
            f"S {len(s)} {s}",
        ]
        for erwartet in soll:
            nr, ist = next(it, (nr, "<Spur endet>"))
            if ist != erwartet:
                return (f"Schritt {n + 1} ({z}), Zeile {nr}, Struktur {erwartet[0]}: "
                        f"Soll '{erwartet[:120]}', Ist '{ist[:120]}'")
        n += 1
    else:
        return "Spur ohne ENDE"
    if n != schritte:
        return f"{n} Schritte statt {schritte}"
    return None

if __name__ == "__main__":
    with open(sys.argv[1], errors="replace") as f:
        fehler = pruefe(f.read().split("\n"), int(sys.argv[2]), int(sys.argv[3]))
    if fehler:
        print(fehler)
        sys.exit(1)
