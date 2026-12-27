#!/usr/bin/env python3
"""#3782 FDC-15: Zielbindung. x86-64 ist die Referenz, arm64/riscv64 der Kandidat.

  tools/fdc_zielvergleich.py beleg <quelle.lyx> <eingaben> --ziel arm64|riscv64
      --out <beleg.json> [--lyxc <p>] [--std-path <p>] [-- <Schalter>]
  tools/fdc_zielvergleich.py pruefe <beleg.json> <quelle.lyx> <eingaben> --ziel <z> [...]

Eingaben: eine Zeile je Ereignis, beide Programme lesen sie auf stdin.
Beobachtet werden stdout (mit Reihenfolge) und Exit-Code. Fristen und
Hardwareeffekte werden NICHT beobachtet; der Kandidat laeuft unter qemu.
Klasse: EXAKT (bytegleiches Erzeugnis), STICHPROBE, OFFEN. Vollstaendige endliche
Vergleiche liefert tools/behaviour_compare.py (@portable).
rc 0 ohne Abweichung bzw. Beleg gueltig; 1 Abweichung bzw. Beleg ungueltig; 2 offen.
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile

WURZEL = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QEMU = {z: n + "-static" if shutil.which(n + "-static") else n
        for z, n in (("arm64", "qemu-aarch64"), ("riscv64", "qemu-riscv64"))}
FRIST = 120


class Offen(Exception):
    pass


def lauf(befehl, eingabe=b""):
    try:
        r = subprocess.run(befehl, input=eingabe, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=FRIST)
    except subprocess.TimeoutExpired:
        raise Offen("Zeitueberschreitung: " + befehl[0])
    return r.returncode, r.stdout


def sha(pfad):
    with open(pfad, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def baue(o, quelle, ziel, aus):
    """Uebersetzen; Rueckgabe: Identitaet des Erzeugnisses."""
    bericht = aus + ".json"
    b = [o["lyxc"], "--std-path=" + o["std"], quelle, "-o", aus, "--evidence-report", bericht] + o["schalter"]
    if ziel:
        b.append("--target=" + ziel)
    rc, text = lauf(b)
    if rc != 0:
        raise Offen("Bau fuer %s gescheitert: %s" % (ziel or "x86-64", text.decode(errors="replace")[-400:]))
    with open(bericht, encoding="utf-8") as f:
        e = json.load(f)
    if sha(aus) != e["subject"]["artifact_sha256"]:
        raise Offen("Bericht gehoert nicht zum Erzeugnis")
    return {"artifact_sha256": sha(aus), "compiler": e["compiler"], "target_profile": e["target_profile"],
            "options": e["options"], "sources": e["sources"],
            "option_files": {a: sha(a) for a in o["schalter"] if os.path.isfile(a)}}


def vorbedingung(o, ziel, d):
    """#3638: ohne den gemessenen Fix keine Aussage ueber dieses Ziel."""
    q = os.path.join(WURZEL, "tests", "differenz", "static_fabrik_3638.lyx")
    exe = os.path.join(d, "v")
    baue(dict(o, schalter=[]), q, ziel, exe)
    with open(q[:-4] + ".expected", "rb") as f:
        soll = f.read()
    if lauf([QEMU[ziel], exe]) != (0, soll):
        raise Offen("Pfad %s gesperrt: #3638 (statische Fabrik) verhaelt sich falsch" % ziel)


def kleinster_ablauf(alt, neu, zeilen):
    """Zeilen streichen, solange der Unterschied bleibt (hoechstens 200 Laeufe)."""
    anders = lambda z: lauf(alt, b"".join(z)) != lauf(neu, b"".join(z))
    n, rest = max(len(zeilen) // 2, 1), 200
    while rest and zeilen:
        i, gekuerzt = 0, False
        while i < len(zeilen) and rest:
            probe = zeilen[:i] + zeilen[i + n:]
            rest -= 1
            if anders(probe):
                zeilen, gekuerzt = probe, True
            else:
                i += n
        if n == 1 and not gekuerzt:
            break
        n = max(n // 2, 1)
    return zeilen


def beleg(o, quelle, eingaben, ziel, d):
    if not shutil.which(QEMU[ziel]):
        raise Offen(QEMU[ziel] + " fehlt: Kandidat nicht ausfuehrbar")
    vorbedingung(o, ziel, d)
    a, k = os.path.join(d, "a"), os.path.join(d, "k")
    ref, kand = baue(o, quelle, None, a), baue(o, quelle, ziel, k)
    with open(eingaben, "rb") as f:
        daten = f.read()
    if not daten.strip():
        raise Offen("keine Eingaben")
    alt, neu = [a], [QEMU[ziel], k]
    x, y = lauf(alt, daten), lauf(neu, daten)
    if lauf(alt, daten) != x:
        raise Offen("Referenz liefert bei gleichen Eingaben Verschiedenes")
    e = {"schema": "lyx.fdc-target/1.0", "target": ziel, "runtime": lauf([QEMU[ziel], "--version"])[1].decode().split("\n")[0],
         "reference": ref, "candidate": kand, "inputs_sha256": sha(eingaben), "events": len(daten.splitlines()),
         "observations": ["stdout mit Reihenfolge", "Exit-Code"],
         "not_observed": ["Fristen", "Hardwareeffekte", "Wirkungen ausserhalb von stdout"],
         "classification": "EXAKT" if ref["artifact_sha256"] == kand["artifact_sha256"] else "STICHPROBE",
         "result": "gleich" if x == y else "abweichend"}
    if x != y:
        z = kleinster_ablauf(alt, neu, daten.splitlines(keepends=True))
        e["counterexample"] = {"input": b"".join(z).decode(errors="replace"),
                               "reference": repr(lauf(alt, b"".join(z))), "candidate": repr(lauf(neu, b"".join(z)))}
    return e


def main():
    a = sys.argv[1:]
    o = {"lyxc": os.path.join(WURZEL, "lyxc"), "std": WURZEL, "schalter": []}
    if "--" in a:
        o["schalter"] = a[a.index("--") + 1:]
        a = a[:a.index("--")]
    w = {"--lyxc": None, "--std-path": None, "--ziel": None, "--out": None}
    for k in w:
        if k in a:
            i = a.index(k)
            w[k] = a[i + 1]
            del a[i:i + 2]
    o["lyxc"] = os.path.abspath(w["--lyxc"] or o["lyxc"])
    o["std"] = os.path.abspath(w["--std-path"] or o["std"])
    ziel = w["--ziel"]
    if ziel not in QEMU or not ((a[:1] == ["beleg"] and len(a) == 3 and w["--out"]) or (a[:1] == ["pruefe"] and len(a) == 4)):
        print(__doc__)
        return 2
    try:
        with tempfile.TemporaryDirectory() as d:
            neu = beleg(o, a[-2], a[-1], ziel, d)
        if a[0] == "beleg":
            with open(w["--out"], "w", encoding="utf-8") as f:
                json.dump(neu, f, indent=1)
            print("%s %s %s (%d Ereignisse)" % (neu["result"].upper(), neu["classification"], ziel, neu["events"]))
            if neu["result"] != "gleich":
                print("Kleinster Ablauf: %(input)r Referenz %(reference)s Kandidat %(candidate)s" % neu["counterexample"])
            return 0 if neu["result"] == "gleich" else 1
        with open(a[1], encoding="utf-8") as f:
            alt = json.load(f)
        anders = sorted(k for k in set(alt) | set(neu) if alt.get(k) != neu.get(k))
        if anders:
            print("UNGUELTIG: geaendert: " + ", ".join(anders))
            return 1
        if neu["result"] != "gleich":
            print("UNGUELTIG: Beleg haelt eine Abweichung fest")
            return 1
        print("GUELTIG %s %s" % (neu["classification"], ziel))
        return 0
    except (Offen, OSError, ValueError, KeyError) as x:
        print("OFFEN: " + str(x))
        return 2


if __name__ == "__main__":
    sys.exit(main())
