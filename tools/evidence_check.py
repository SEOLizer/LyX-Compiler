#!/usr/bin/env python3
"""#3754: unabhaengiger Pruefer fuer lyx.evidence/1.0.

  tools/evidence_check.py <bericht.json> <erzeugnis>            Entwicklungsprofil
  tools/evidence_check.py <bericht.json> <erzeugnis> --release <richtlinie.json>
      [--timeout <s>] [--behaviour <referenzen.json>] -- <lyxc> <quelle> <Schalter wie beim Bau, ohne -o>   (#3756)

Ausgabe: erste Zeile OK, GESPERRT, STALE oder ERROR. rc 0 / 1 / 2.
Das Entwicklungsprofil prueft Schema und Erzeugnis und nennt offene
Verpflichtungen; es gibt nichts frei. --release uebersetzt selbst neu und
vergleicht: ein geaenderter Bericht oder ein anderer Stand sperrt, weil er vom
Neubau abweicht. Beschrieben in docs/edp-freigabe.md.
--freigabe <version> (#3736) prueft nur den Bericht, ohne Neubau.
Er prueft keine Signatur.
"""
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


# Nachweisarten, die eine harte Verpflichtung erfuellen.
HART = {"STATIC_PROOF", "STATIC_BOUND", "EXACT_ARTIFACT", "EXHAUSTIVE"}
DURCHSETZUNG = {"build-fehler", "ci-sperre", "information"}

STATUS = {"PASS", "FAIL", "UNPROVEN", "UNSUPPORTED", "ERROR", "STALE"}
ARTEN = {None, "STATIC_PROOF", "STATIC_BOUND", "EXACT_ARTIFACT", "EXHAUSTIVE",
         "TESTED", "MEASURED", "ESTIMATED", "ASSUMED"}
# Zusaetze: `capability` an dieser Art (#3680), `fdc` an jeder fdc_*-Art (#3774).
CAPABILITY = {"schema_version", "registry", "abi", "profile", "result", "roots", "declared",
              "forbidden", "required", "unknown_targets", "assumed", "gc_functions",
              "removed_symbols", "static_check", "runtime_policy", "tests_executed"}
KOPF = {"schema", "compiler", "checker", "target_profile", "options", "subject",
        "sources", "obligations", "open_obligations"}
PFLICHT = {"id", "kind", "unit", "symbol", "origin", "model_version", "domain",
           "events", "behaviour", "deadline", "required_evidence", "enforcement",
           "target_profile", "limit", "limit_unit", "value", "status",
           "evidence_kind", "evidence_ref", "open", "call_closure", "assumptions"}


# ── #3774: eigene Nachrechnung der FDC-Entscheidungen, ohne lyxc ─────────────
# Nachrechenbar: fdc_domain, fdc_trigger_<n> (Zeuge) und fdc_reactions (Tabelle).
# Alles andere braucht den Funktionsrumpf und bleibt gemeinsame Abhaengigkeit mit lyxc.
TOKEN = re.compile(r"\s*(\|\||&&|==|!=|<=|>=|[<>+\-*()!]|\d+|[A-Za-z_][A-Za-z_0-9.]*)")
BLOCK = {"version", "model", "inputs", "assume", "clause", "witness", "reactions"}


def werte(text, env):
    toks, pos, text = [], 0, text.split("//")[0].rstrip()
    while pos < len(text):
        m = TOKEN.match(text, pos)
        if not m:
            raise ValueError("unbekanntes Zeichen in: " + text)
        toks.append(m.group(1))
        pos = m.end()
    i = 0

    def nimm(*w):
        nonlocal i
        if i < len(toks) and toks[i] in w:
            i += 1
            return toks[i - 1]
        return None

    def muss(w):
        if not nimm(w):
            raise ValueError("'%s' erwartet in: %s" % (w, text))

    def oder():
        v = und()
        while nimm("||", "or"):
            v = und() or v
        return v

    def und():
        v = vergleich()
        while nimm("&&", "and"):
            v = vergleich() and v
        return v

    def vergleich():
        v = summe()
        o = nimm("==", "!=", "<", "<=", ">", ">=")
        if not o:
            return v
        w = summe()
        return {"==": v == w, "!=": v != w, "<": v < w, "<=": v <= w, ">": v > w, ">=": v >= w}[o]

    def summe():
        v = produkt()
        while True:
            o = nimm("+", "-")
            if not o:
                return v
            v = v + produkt() if o == "+" else v - produkt()

    def produkt():
        v = unaer()
        while nimm("*"):
            v *= unaer()
        return v

    def unaer():
        if nimm("-"):
            return -unaer()
        if nimm("!", "not"):
            return not unaer()
        nonlocal i
        if i >= len(toks):
            raise ValueError("unvollstaendig: " + text)
        t = toks[i]
        i += 1
        if t == "(":
            v = oder()
            muss(")")
            return v
        if t in ("math", "old"):
            muss("(")
            v = oder()
            muss(")")
            return v
        if t.isdigit():
            return int(t)
        if t in ("true", "false"):
            return t == "true"
        return env[t]

    v = oder()
    if i != len(toks):
        raise ValueError("ueberzaehlig in: " + text)
    return v


def _zeuge(f):
    env = f["witness"]
    if not isinstance(env, dict) or set(env) != {e["name"] for e in f["inputs"]}:
        return False
    if not all(e["lo"] <= env[e["name"]] <= e["hi"] for e in f["inputs"]):
        return False
    return all(werte(a, env) for a in f["assume"])


def nachrechnen(p):
    """True/False = Nachrechnung bestaetigt/widerspricht PASS, None = nicht nachrechenbar."""
    f, art = p["fdc"], p["kind"]
    try:
        if art == "fdc_domain":
            return _zeuge(f)
        if art.startswith("fdc_trigger_"):
            return _zeuge(f) and bool(werte(f["clause"], f["witness"]))
        if art == "fdc_reactions":
            t = f["reactions"]
            zug = {(s, e): z for s, e, z in t["moves"]}
            da, rand = {t["initial"]}, [t["initial"]]
            while rand:
                s = rand.pop()
                for e in range(t["events"]):
                    if (s, e) not in zug:
                        return False
                    if zug[(s, e)] not in da:
                        da.add(zug[(s, e)])
                        rand.append(zug[(s, e)])
            return t["initial"] >= 0 and t["events"] > 0
    except (KeyError, TypeError, ValueError, AttributeError):
        return False
    return None


def schema(b):
    if set(b) != KOPF or b["schema"] != "lyx.evidence/1.0":
        raise ValueError("Kopffelder oder Schemaname")
    ids = []
    for p in b["obligations"]:
        art, extra = str(p.get("kind")), set()
        if art == "capability":
            extra = {"capability"}
            if set(p.get("capability", ())) != CAPABILITY:
                raise ValueError("Capability-Zusatz von " + p["id"])
        if art == "flow" and "flow" in p:   # #3722
            extra = {"flow"}
        if art.startswith("fdc_"):
            extra = {"fdc"}
            f = p.get("fdc")
            if not isinstance(f, dict) or set(f) != BLOCK or f["version"] != "lyx.fdc/1":
                raise ValueError("fdc-Zusatz von " + str(p.get("id")))
        d = p.get("depends")   # #3760, gelesen von tools/evidence_graph.py
        if "depends" in p:
            if not (isinstance(d, dict) and set(d) == {"closure", "residue"} and d["closure"]
                    and all(set(f) == {"fn", "sha256", "calls"} for f in d["closure"])):
                raise ValueError("depends von " + str(p.get("id")))
            extra = extra | {"depends"}
        if set(p) - extra != PFLICHT:
            raise ValueError("Felder der Verpflichtung %s: %s" % (p.get("id"), sorted(set(p) ^ PFLICHT)))
        if p["status"] not in STATUS or p["evidence_kind"] not in ARTEN:
            raise ValueError("Status/Nachweisart von " + p["id"])
        if p["status"] == "PASS" and p["evidence_kind"] is None:
            raise ValueError("PASS ohne Nachweisart: " + p["id"])
        ids.append(p["id"])
    if len(ids) != len(set(ids)):
        raise ValueError("doppelte Kennung")
    if b["open_obligations"] != [p["id"] for p in b["obligations"] if p["status"] != "PASS"]:
        raise ValueError("open_obligations passt nicht zu den Status")


def sha(pfad):
    with open(pfad, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def felder(o, soll, was):
    if not isinstance(o, dict) or set(o) != soll or not all(isinstance(o[k], str) and o[k].strip() for k in soll):
        raise ValueError("%s braucht genau %s, alle nicht leer" % (was, sorted(soll)))


def richtlinie(pfad):
    with open(pfad, encoding="utf-8") as f:
        r = json.load(f)
    if not isinstance(r, dict) or set(r) - {"target_profile", "required", "accepted_assumptions", "exceptions", "fdc"}:
        raise ValueError("Richtlinie: unbekannter Schluessel")
    if not isinstance(r.get("target_profile"), str) or not isinstance(r.get("required"), list):
        raise ValueError("Richtlinie braucht target_profile und required")
    return r


def fdc_regeln(b, r, gruende):
    """#3774: Pflichtliste und Nachrechnung. Rueckgabe: Kennungen der FDC-Pflichten."""
    fdc = {p["id"]: p for p in b["obligations"] if p["kind"].startswith("fdc_")}
    soll = r.get("fdc")
    if soll is None:
        if fdc:
            gruende.append("LYX-EVID-010: Bericht mit FDC-Pflichten, aber Richtlinie ohne Abschnitt fdc")
        return set(fdc)
    if set(soll) != {"version", "obligations"} or not isinstance(soll["version"], str) or not soll["version"].strip():
        raise ValueError("Richtlinie fdc braucht version und obligations")
    liste = soll["obligations"]
    for e in liste:
        if set(e) != {"id", "evidence"} or not e["evidence"] or not set(e["evidence"]) <= HART:
            raise ValueError("fdc-Pflicht braucht id und evidence aus %s: %s" % (sorted(HART), e))
    ids = [e["id"] for e in liste]
    if not ids:
        gruende.append("LYX-EVID-010: leere FDC-Pflichtliste")
    gruende += ["LYX-EVID-010: Pflicht doppelt in der Liste: " + i for i in sorted({i for i in ids if ids.count(i) > 1})]
    gruende += ["LYX-EVID-010: unbekannte Pflicht, nicht in der Liste: " + i for i in sorted(set(fdc) - set(ids))]
    gruende += ["LYX-EVID-010: verlangte Verpflichtung fehlt: " + i for i in sorted(set(ids) - set(fdc))]
    for e in liste:
        p = fdc.get(e["id"])
        if p and p["status"] == "PASS" and p["evidence_kind"] not in e["evidence"]:
            gruende.append("LYX-EVID-004: falsche Belegart %s an %s, verlangt %s"
                           % (p["evidence_kind"], e["id"], ", ".join(e["evidence"])))
    nach, offen = [], []
    for p in fdc.values():
        if p["status"] != "PASS":
            continue
        ok = nachrechnen(p)
        (offen if ok is None else nach).append(p["id"])
        if ok is False:
            gruende.append("LYX-EVID-011: Nachrechnung widerspricht: " + p["id"])
    print("NACHGERECHNET: " + (", ".join(nach) or "nichts"))
    print("NICHT NACHGERECHNET (gemeinsame Abhaengigkeit lyxc): " + (", ".join(offen) or "nichts"))
    return set(fdc) | set(ids)


def ausnahmen(r, gruende):
    gueltig = {}
    for a in r.get("exceptions", []):
        try:
            felder(a, {"id", "owner", "reason", "expires"}, "Ausnahme")
            if "*" in a["id"] or "?" in a["id"]:
                raise ValueError("Ausnahme ohne Platzhalter: " + a["id"])
            ende = datetime.date.fromisoformat(a["expires"])
        except (ValueError, TypeError) as e:
            gruende.append("LYX-EVID-009: Ausnahme ungueltig: %s" % e)
            continue
        if ende < datetime.date.today():
            gruende.append("LYX-EVID-009: Ausnahme abgelaufen am %s: %s" % (a["expires"], a["id"]))
        else:
            gueltig[a["id"]] = a
    return gueltig


def neubau(befehl, erzeugnis, frist):
    """Uebersetzt in ein leeres Verzeichnis; Rueckgabe (bericht, sha256)."""
    verboten = ("-o", "--evidence-report", "--capability-report", "--perf-report")
    if any(a == v or a.startswith(v + "=") for a in befehl[1:] for v in verboten):
        raise ValueError("Bauzeile ohne -o und ohne Berichtsschalter angeben")
    with tempfile.TemporaryDirectory() as d:
        ziel = os.path.join(d, os.path.basename(erzeugnis))
        neu = os.path.join(d, "neu.evidence.json")
        p = subprocess.run(befehl + ["-o", ziel, "--evidence-report", neu],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=frist)
        if p.returncode != 0 or not os.path.exists(neu):
            raise ValueError("Neubau gescheitert (rc %d): %s"
                             % (p.returncode, p.stdout.decode(errors="replace")[-600:].strip()))
        with open(neu, encoding="utf-8") as f:
            return json.load(f), sha(ziel)


def verhalten(b, befehl, referenzen):
    """#3763: fuehrt den Vergleich selbst aus (kein Ergebnis aus fremder Hand) und
    traegt das Urteil in die Verpflichtungen ein. Rueckgabe: Zusatzgruende."""
    import behaviour_compare as bc   # liegt neben diesem Pruefer
    quellen = [x for x in befehl[1:] if x.endswith(".lyx")]
    std = [x.split("=", 1)[1] for x in befehl[1:] if x.startswith("--std-path=")]
    wurzel = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if len(quellen) != 1:
        raise ValueError("--behaviour braucht genau eine .lyx in der Bauzeile")
    erg = bc.pruefe(os.path.abspath(quellen[0]), os.path.abspath(referenzen), os.path.abspath(befehl[0]),
                    os.path.abspath(std[0] if std else wurzel), bc.aus_bericht(b),
                    [x for x in befehl[1:] if x != quellen[0] and not x.startswith("--std-path=")])
    nach = {p["id"]: p for p in b["obligations"]}
    gruende = []
    for e in erg:
        p = nach[e["id"]]
        p["status"], p["evidence_kind"] = e["status"], e["evidence_kind"]
        p["evidence_ref"] = "tools/behaviour_compare.py" if e["status"] == "PASS" else None
        p["open"] = e.get("counterexample") or e.get("open") or "%s Eingaben verglichen" % e.get("executed")
        print("VERGLEICH %s %s %s: %s" % (e["status"], e["evidence_kind"], e["id"], p["open"]))
    return gruende


def freigabe(bericht, erzeugnis, politik, befehl, frist, vergleich=None):
    with open(bericht, encoding="utf-8") as f:
        b = json.load(f)
    if "synthetic" in b:
        print("GESPERRT\nLYX-EVID-007: synthetischer Bericht ist fuer eine Freigabe unzulaessig")
        return 1
    schema(b)
    r = richtlinie(politik)
    gruende, ausgenommen = [], []
    try:
        neu, neu_sha = neubau(befehl, erzeugnis, frist)
    except subprocess.TimeoutExpired:
        print("GESPERRT\nLYX-EVID-004: UNPROVEN: Neubau ueberschreitet das Zeitlimit von %s s" % frist)
        return 1
    alt = [k for k in ("schema", "compiler", "checker", "target_profile", "options", "sources") if b[k] != neu[k]]
    if sha(erzeugnis) != b["subject"]["artifact_sha256"]:
        alt.append("Erzeugnis")
    if not b["compiler"].get("build_id"):
        alt.append("Compilerkennung fehlt")
    if alt:
        gruende.append("LYX-EVID-005: veralteter Bericht (STALE), anderer Stand: " + ", ".join(alt))
    else:
        if sha(erzeugnis) != neu_sha or b != neu:
            a = {p["id"]: p for p in b["obligations"]}
            n = {p["id"]: p for p in neu["obligations"]}
            ids = sorted(k for k in set(a) | set(n) if a.get(k) != n.get(k))
            gruende.append("LYX-EVID-006: manipulierter Bericht, weicht vom Neubau ab: "
                           + (", ".join(ids) or "Kopffelder"))
    if b["target_profile"].get("name") != r["target_profile"]:
        gruende.append("LYX-EVID-005: Zielprofil %s, verlangt %s"
                       % (b["target_profile"].get("name"), r["target_profile"]))
    if not b["obligations"]:
        gruende.append("LYX-EVID-010: keine Verpflichtung im Bericht")
    ids = {p["id"] for p in b["obligations"]}
    gruende += ["LYX-EVID-010: verlangte Verpflichtung fehlt: %s" % v for v in r["required"] if v not in ids]
    akzeptiert = r.get("accepted_assumptions", [])
    frei = ausnahmen(r, gruende)
    pflicht_fdc = fdc_regeln(b, r, gruende)
    if vergleich:
        gruende += verhalten(b, befehl, vergleich)
    for p in b["obligations"]:
        # Was die Richtlinie verlangt, ist hart, auch wenn der Bericht es nur informativ fuehrt.
        if p["enforcement"] not in DURCHSETZUNG:
            gruende.append("LYX-EVID-004: unbekannte Durchsetzung %s: %s" % (p["enforcement"], p["id"]))
        if p["enforcement"] == "information" and p["id"] not in r["required"] and p["id"] not in pflicht_fdc:
            continue
        maengel = []
        if p["status"] != "PASS":
            maengel.append("Status %s" % p["status"])
        elif p["evidence_kind"] not in HART:
            maengel.append("Nachweisart %s erfuellt keine harte Schranke" % p["evidence_kind"])
        elif not p["evidence_ref"]:
            maengel.append("PASS ohne Belegreferenz")
        # FDC kennt keine Ausnahme: sie erzeugt keinen Beleg und keine regulaere Freigabe.
        a = None if p["kind"].startswith("fdc_") else frei.get(p["id"])
        # Eine nachgewiesene Verletzung laesst sich nicht ausnehmen.
        if a and maengel and p["status"] in ("PASS", "UNPROVEN", "UNSUPPORTED"):
            ausgenommen.append("AUSNAHME %s (Status %s, kein PASS): %s, %s, bis %s"
                               % (p["id"], p["status"], a["owner"], a["reason"], a["expires"]))
            continue
        for m in maengel:
            gruende.append("LYX-EVID-004: %s: %s; Grund: %s; Aufrufpfad: %s; Abhilfe: Nachweis herstellen"
                           " oder befristete Ausnahme mit Verantwortlichem" % (p["id"], m, p["open"], p["call_closure"]))
        gruende += ["LYX-EVID-008: Annahme nicht akzeptiert an %s: %s (%s, %s)"
                    % (p["id"], x["text"], x["owner"], x["source"])
                    for x in p["assumptions"] if x not in akzeptiert]
    print("GESPERRT" if gruende else "OK %s (%d Ausnahme(n))" % (b["subject"]["artifact_sha256"], len(ausgenommen)))
    for z in gruende + ausgenommen:
        print(z)
    return 1 if gruende else 0


def main():
    if "--release" in sys.argv:
        a = sys.argv[1:]
        frist = 600
        try:
            t = a.index("--")
            vorn, befehl = a[:t], a[t + 1:]
            if "--timeout" in vorn:
                i = vorn.index("--timeout")
                frist = float(vorn[i + 1])
                del vorn[i:i + 2]
            vergleich = None
            if "--behaviour" in vorn:
                i = vorn.index("--behaviour")
                vergleich = vorn[i + 1]
                del vorn[i:i + 2]
            if len(vorn) != 4 or vorn[2] != "--release" or not befehl:
                raise ValueError("Aufruf: <bericht> <erzeugnis> --release <richtlinie> [--timeout s] -- <lyxc> ...")
            return freigabe(vorn[0], vorn[1], vorn[3], befehl, frist, vergleich)
        except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError) as e:
            print("ERROR", e)
            return 2
    if len(sys.argv) not in (3, 5) or (len(sys.argv) == 5 and sys.argv[3] != "--freigabe"):
        print("ERROR Aufruf: evidence_check.py <bericht.json> <erzeugnis> [--release <richtlinie> -- <lyxc> ...]")
        return 2
    try:
        with open(sys.argv[1], encoding="utf-8") as f:
            b = json.load(f)
        schema(b)
        soll = b["subject"]["artifact_sha256"]
        if soll is None:
            raise ValueError("Bericht ohne Erzeugnis")
        with open(sys.argv[2], "rb") as f:
            ist = hashlib.sha256(f.read()).hexdigest()
    except (OSError, ValueError, KeyError, TypeError) as e:
        print("ERROR", e)
        return 2
    if ist != soll:
        if any(p["id"].split("/")[-1].startswith("max_") for p in b["obligations"]):
            print("LYX-PERF-006: Abbild weicht vom Nachweis ab", file=sys.stderr)
        print("STALE Erzeugnis passt nicht zum Bericht: %s statt %s" % (ist, soll))
        return 1
    if len(sys.argv) == 5:
        if b["compiler"].get("version") != sys.argv[4]:
            print("STALE Bericht von lyxc %s, verlangt %s" % (b["compiler"].get("version"), sys.argv[4]))
            return 1
        if not b["obligations"]:
            print("GESPERRT keine Verpflichtung im Bericht")
            return 1
        if any(p["kind"].startswith("fdc_") for p in b["obligations"]):
            print("GESPERRT FDC-Pflichten brauchen --release mit Pflichtliste")
            return 1
        offen = [p for p in b["obligations"] if p["enforcement"] != "information"
                 and (p["status"] != "PASS" or p["evidence_kind"] not in HART)]
        if offen:
            print("GESPERRT " + ", ".join("%s %s" % (p["status"], p["id"]) for p in offen))
            return 1
    print("OK", ist)
    if len(sys.argv) == 3:
        for p in b["obligations"]:
            if p["status"] != "PASS":
                print("OFFEN %s %s: %s" % (p["status"], p["id"], p["open"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
