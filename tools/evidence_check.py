#!/usr/bin/env python3
"""#3754: unabhaengiger Pruefer fuer lyx.evidence/1.0.

  tools/evidence_check.py <bericht.json> <erzeugnis>            Entwicklungsprofil
  tools/evidence_check.py <bericht.json> <erzeugnis> --release <richtlinie.json>
      [--timeout <s>] -- <lyxc> <quelle> <Schalter wie beim Bau, ohne -o>   (#3756)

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
import subprocess
import sys
import tempfile

# Nachweisarten, die eine harte Verpflichtung erfuellen.
HART = {"STATIC_PROOF", "STATIC_BOUND", "EXACT_ARTIFACT", "EXHAUSTIVE"}
DURCHSETZUNG = {"build-fehler", "ci-sperre", "information"}

STATUS = {"PASS", "FAIL", "UNPROVEN", "UNSUPPORTED", "ERROR", "STALE"}
ARTEN = {None, "STATIC_PROOF", "STATIC_BOUND", "EXACT_ARTIFACT", "EXHAUSTIVE",
         "TESTED", "MEASURED", "ESTIMATED", "ASSUMED"}
ZUSATZ = {"capability"}   # #3680, nur an der Verpflichtung dieser Art
CAPABILITY = {"schema_version", "registry", "abi", "profile", "result", "roots", "declared",
              "forbidden", "required", "unknown_targets", "assumed", "gc_functions",
              "removed_symbols", "static_check", "runtime_policy", "tests_executed"}
KOPF = {"schema", "compiler", "checker", "target_profile", "options", "subject",
        "sources", "obligations", "open_obligations"}
PFLICHT = {"id", "kind", "unit", "symbol", "origin", "model_version", "domain",
           "events", "behaviour", "deadline", "required_evidence", "enforcement",
           "target_profile", "limit", "limit_unit", "value", "status",
           "evidence_kind", "evidence_ref", "open", "call_closure", "assumptions"}


def schema(b):
    if set(b) != KOPF or b["schema"] != "lyx.evidence/1.0":
        raise ValueError("Kopffelder oder Schemaname")
    ids = []
    for p in b["obligations"]:
        if p.get("kind") == "capability" and set(p.get("capability", ())) != CAPABILITY:
            raise ValueError("Capability-Zusatz von " + p["id"])
        if set(p) - (ZUSATZ if p.get("kind") == "capability" else set()) != PFLICHT:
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
    if not isinstance(r, dict) or set(r) - {"target_profile", "required", "accepted_assumptions", "exceptions"}:
        raise ValueError("Richtlinie: unbekannter Schluessel")
    if not isinstance(r.get("target_profile"), str) or not isinstance(r.get("required"), list):
        raise ValueError("Richtlinie braucht target_profile und required")
    return r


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


def freigabe(bericht, erzeugnis, politik, befehl, frist):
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
    alt = [k for k in ("schema", "compiler", "checker", "options", "sources") if b[k] != neu[k]]
    if sha(erzeugnis) != b["subject"]["artifact_sha256"]:
        alt.append("Erzeugnis")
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
    for p in b["obligations"]:
        # Was die Richtlinie verlangt, ist hart, auch wenn der Bericht es nur informativ fuehrt.
        if p["enforcement"] not in DURCHSETZUNG:
            gruende.append("LYX-EVID-004: unbekannte Durchsetzung %s: %s" % (p["enforcement"], p["id"]))
        if p["enforcement"] == "information" and p["id"] not in r["required"]:
            continue
        maengel = []
        if p["status"] != "PASS":
            maengel.append("Status %s" % p["status"])
        elif p["evidence_kind"] not in HART:
            maengel.append("Nachweisart %s erfuellt keine harte Schranke" % p["evidence_kind"])
        elif not p["evidence_ref"]:
            maengel.append("PASS ohne Belegreferenz")
        a = frei.get(p["id"])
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
            if len(vorn) != 4 or vorn[2] != "--release" or not befehl:
                raise ValueError("Aufruf: <bericht> <erzeugnis> --release <richtlinie> [--timeout s] -- <lyxc> ...")
            return freigabe(vorn[0], vorn[1], vorn[3], befehl, frist)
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
