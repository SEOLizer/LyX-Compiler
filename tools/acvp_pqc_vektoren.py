#!/usr/bin/env python3
"""Duennt die NIST-ACVP-Vektoren auf Zeilendateien fuer die PQC-KAT aus (#3023).

Aufruf: acvp_pqc_vektoren.py <verzeichnis mit den internalProjection.json> <ziel>
Quelle: https://github.com/usnistgov/ACVP-Server  gen-val/json-files/<Gruppe>/,
je Datei als <Gruppe>.json abgelegt.

Zeilenform: <op> <parametersatz> <hex> ...   ("-" = leere Zeichenkette)
"""
import json, os, sys

src, dst = sys.argv[1], sys.argv[2]


def gruppen(name):
    with open(os.path.join(src, name + ".json")) as f:
        return json.load(f)["testGroups"]


def h(x):
    return x.lower() if x else "-"


def kurz(tests, n, key="message"):
    """die n Faelle mit der kuerzesten Nachricht, in Vektorreihenfolge"""
    wahl = sorted(sorted(tests, key=lambda t: (len(t.get(key, "")), t["tcId"]))[:n],
                  key=lambda t: t["tcId"])
    return wahl


def schreiben(datei, zeilen):
    with open(os.path.join(dst, datei), "w") as f:
        f.write("".join(z + "\n" for z in zeilen))


# ── ML-KEM ───────────────────────────────────────────────────────────────────
kem = []
for g in gruppen("ML-KEM-keyGen-FIPS203"):
    p = g["parameterSet"].split("-")[-1]
    for t in g["tests"][:2]:
        kem.append(" ".join(["kg", p, h(t["d"]), h(t["z"]), h(t["ek"]), h(t["dk"])]))
for g in gruppen("ML-KEM-encapDecap-FIPS203"):
    p = g["parameterSet"].split("-")[-1]
    if g["function"] == "encapsulation":
        for t in g["tests"][:3]:
            kem.append(" ".join(["enc", p, h(t["ek"]), h(t["m"]), h(t["c"]), h(t["k"])]))
    if g["function"] == "decapsulation":
        for t in g["tests"][:4]:
            kem.append(" ".join(["dec", p, h(t["dk"]), h(t["c"]), h(t["k"])]))
schreiben("mlkem.kat", kem)

# ── ML-DSA ───────────────────────────────────────────────────────────────────
dsa = []
for g in gruppen("ML-DSA-keyGen-FIPS204"):
    p = g["parameterSet"].split("-")[-1]
    for t in g["tests"][:3]:
        dsa.append(" ".join(["kg", p, h(t["seed"]), h(t["pk"]), h(t["sk"])]))


def art(g):
    """'ext' = reine Variante mit Kontext, 'int' = Sign_internal ohne externes mu"""
    if g.get("externalMu"):
        return None
    if g["signatureInterface"] == "external" and g["preHash"] == "pure":
        return "ext"
    if g["signatureInterface"] == "internal":
        return "int"
    return None


for g in gruppen("ML-DSA-sigGen-FIPS204"):
    p = g["parameterSet"].split("-")[-1]
    a = art(g)
    if a is None or not g["deterministic"]:
        continue
    for t in kurz(g["tests"], 3):
        dsa.append(" ".join(["sg" + a, p, h(t["sk"]), h(t["message"]),
                             h(t.get("context", "")), h(t["signature"])]))
for g in gruppen("ML-DSA-sigVer-FIPS204"):
    p = g["parameterSet"].split("-")[-1]
    a = art(g)
    if a is None:
        continue
    # je Ablehnungsgrund (und fuer "gueltig") genau den kuerzesten Fall
    je_grund = {}
    for t in sorted(g["tests"], key=lambda t: (len(t["message"]), t["tcId"])):
        je_grund.setdefault(t["reason"], t)
    for t in sorted(je_grund.values(), key=lambda t: t["tcId"]):
        dsa.append(" ".join(["sv" + a, p, h(t["pk"]), h(t["message"]),
                             h(t.get("context", "")), h(t["signature"]),
                             "01" if t["testPassed"] else "00"]))
schreiben("mldsa.kat", dsa)

# ── SLH-DSA (SHA2-128s und SHA2-256s) ────────────────────────────────────────
slh = []
NAMEN = {"SLH-DSA-SHA2-128s": "128", "SLH-DSA-SHA2-256s": "256"}
for g in gruppen("SLH-DSA-keyGen-FIPS205"):
    p = NAMEN.get(g["parameterSet"])
    if p:
        for t in g["tests"][:1]:
            slh.append(" ".join(["kg", p, h(t["skSeed"]), h(t["skPrf"]), h(t["pkSeed"]),
                                 h(t["pk"]), h(t["sk"])]))
for g in gruppen("SLH-DSA-sigGen-FIPS205"):
    p = NAMEN.get(g["parameterSet"])
    if not p or not g["deterministic"]:
        continue
    a = art(g)
    if a is None:
        continue
    for t in kurz(g["tests"], 1):
        slh.append(" ".join(["sg" + a, p, h(t["sk"]), h(t["message"]),
                             h(t.get("context", "")), h(t["signature"])]))
for g in gruppen("SLH-DSA-sigVer-FIPS205"):
    p = NAMEN.get(g["parameterSet"])
    a = art(g)
    if not p or a != "ext":
        continue
    je_grund = {}
    for t in sorted(g["tests"], key=lambda t: (len(t["message"]), t["tcId"])):
        je_grund.setdefault(t["reason"], t)
    for t in sorted(je_grund.values(), key=lambda t: t["tcId"]):
        slh.append(" ".join(["sv" + a, p, h(t["pk"]), h(t["message"]),
                             h(t.get("context", "")), h(t["signature"]),
                             "01" if t["testPassed"] else "00"]))
schreiben("slhdsa.kat", slh)
