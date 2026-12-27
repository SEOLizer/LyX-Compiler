#!/usr/bin/env python3
"""#3760: Nachweisgraph. Was gilt vom letzten freigegebenen Bericht weiter?

  tools/evidence_graph.py <alt.json> <neu.json>
  tools/evidence_graph.py <alt.json> --limit <Kennung>=<N>

Je Verpflichtung des neuen Berichts eine Zeile:
  WIEDERVERWENDBAR  alle Eingaben gleich
  NEUBEWERTET       nur die Grenze geaendert, alte Schranke neu verglichen
  NEUPRUEFEN        mit Grund, bei neuen Aufrufen mit Pfad
  ENTFALLEN         steht nur im alten Bericht
Letzte Zeile: "Summe: w wiederverwendbar, n neu bewertet, p neu zu pruefen".
rc 0; 1 wenn eine neu bewertete Grenze nicht haelt; 2 bei Eingabefehlern.
--limit uebersetzt nicht: er beantwortet nur, ob die Schranke des ALTEN
Erzeugnisses die neue Grenze halten wuerde.
Der Vergleich ersetzt keine Pruefung: lyxc prueft bei jedem Bau, und
evidence_check.py --release baut weiter selbst neu.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from evidence_check import schema  # noqa: E402

KOPF = ("schema", "compiler", "checker", "target_profile", "options")
# Aus dem Maschinencode gemessen: nur bei bytegleichem Erzeugnis weiterverwendbar.
AM_CODE = {"max_stack", "max_code_size", "max_heap"}


def lies(pfad):
    with open(pfad, encoding="utf-8") as f:
        b = json.load(f)
    schema(b)
    return b


def fremde_quellen(b):
    """Eingaben ausserhalb der Lyx-Quellen (.lyu, Vertrauenslisten ...): ihr Inhalt
    steht in keinem Rumpf- oder Resthash."""
    return {(s["path"], s["sha256"]) for s in b["sources"]
            if not s["path"].startswith("unit:") and not s["path"].endswith(".lyx")}


def pfad(huelle, ziel):
    """Kuerzester Aufrufpfad von einer Wurzel der Huelle zu `ziel`."""
    kanten = {f["fn"]: f["calls"] for f in huelle}
    gerufen = {c for v in kanten.values() for c in v}
    rand = [[k] for k in kanten if k not in gerufen] or [[huelle[0]["fn"]]]
    da = set()
    while rand:
        w = rand.pop(0)
        if w[-1] == ziel:
            return " -> ".join(w)
        for c in kanten.get(w[-1], []):
            if c not in da:
                da.add(c)
                rand.append(w + [c])
    return ziel


def gruende(alt, neu, a, p):
    g = ["Kopf: " + k for k in KOPF if alt[k] != neu[k]]
    if not alt["compiler"].get("build_id"):
        g.append("Compilerkennung fehlt")
    if fremde_quellen(alt) != fremde_quellen(neu):
        g.append("Bibliothek oder Eingabedatei")
    d, e = a.get("depends"), p.get("depends")
    if not d or not e:
        return g + ["keine Abhaengigkeiten im Bericht (offene Huelle oder andere Art)"]
    if d["residue"] != e["residue"]:
        g.append("Deklarationen, Signaturen, Konstanten oder Attribute")
    x = {f["fn"]: f["sha256"] for f in d["closure"]}
    y = {f["fn"]: f["sha256"] for f in e["closure"]}
    g += ["Rumpf geaendert: " + pfad(e["closure"], f) for f in sorted(y) if f in x and x[f] != y[f]]
    g += ["neuer Aufrufpfad: " + pfad(e["closure"], f) for f in sorted(set(y) - set(x))]
    g += ["Aufruf entfallen: " + f for f in sorted(set(x) - set(y))]
    if {f["fn"]: f["calls"] for f in d["closure"]} != {f["fn"]: f["calls"] for f in e["closure"]} and not g:
        g.append("Aufrufkanten geaendert")
    if a["kind"] in AM_CODE and alt["subject"]["artifact_sha256"] != neu["subject"]["artifact_sha256"]:
        g.append("Erzeugnis geaendert (Wert stammt aus dem Maschinencode)")
    return g


def grenze_neu(a, limit):
    """Alte Schranke gegen neue Grenze."""
    if a["status"] != "PASS" or a["value"] is None:
        return "UNPROVEN"
    return "PASS" if a["value"] <= limit else "UNPROVEN"


def main():
    try:
        if len(sys.argv) == 4 and sys.argv[2] == "--limit":
            alt = lies(sys.argv[1])
            kennung, n = sys.argv[3].rsplit("=", 1)
            a = {p["id"]: p for p in alt["obligations"]}[kennung]
            if a["value"] is None:
                raise ValueError("keine Schranke im Bericht: " + kennung)
            st = grenze_neu(a, int(n))
            print("NEUBEWERTET %s: Schranke %s B gegen Grenze %s -> %s" % (kennung, a["value"], n, st))
            return 0 if st == "PASS" else 1
        if len(sys.argv) != 3:
            raise ValueError("Aufruf: <alt.json> <neu.json> | <alt.json> --limit <Kennung>=<N>")
        alt, neu = lies(sys.argv[1]), lies(sys.argv[2])
    except (OSError, ValueError, KeyError, TypeError) as e:
        print("ERROR", e)
        return 2
    vorher = {p["id"]: p for p in alt["obligations"]}
    z = [0, 0, 0]
    rc = 0
    for p in neu["obligations"]:
        a = vorher.pop(p["id"], None)
        g = ["neue Verpflichtung"] if a is None else gruende(alt, neu, a, p)
        if g:
            z[2] += 1
            print("NEUPRUEFEN %s: %s" % (p["id"], "; ".join(g)))
        elif a["limit"] != p["limit"]:
            st = grenze_neu(a, p["limit"])
            z[1] += 1
            rc = rc if st == "PASS" else 1
            print("NEUBEWERTET %s: Grenze %s -> %s, Schranke %s -> %s" % (p["id"], a["limit"], p["limit"], a["value"], st))
        else:
            z[0] += 1
            print("WIEDERVERWENDBAR " + p["id"])
    for k in vorher:
        print("ENTFALLEN " + k)
    print("Summe: %d wiederverwendbar, %d neu bewertet, %d neu zu pruefen" % tuple(z))
    return rc


if __name__ == "__main__":
    sys.exit(main())
