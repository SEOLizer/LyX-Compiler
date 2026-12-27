#!/usr/bin/env python3
"""#3754: unabhaengiger Pruefer fuer lyx.evidence/1.0.

  tools/evidence_check.py <bericht.json> <erzeugnis> [--freigabe <compilerversion>]

Ausgabe: erste Zeile OK, STALE oder ERROR. rc 0 / 1 / 2.
Ohne --freigabe bewertet er keine Freigabe. Mit --freigabe gibt er nur frei
(OK), wenn alle Verpflichtungen PASS sind und die Compiler-Version stimmt;
sonst GESPERRT bzw. STALE (rc 1). Er prueft keine Signatur.
"""
import hashlib
import json
import sys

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


def main():
    if len(sys.argv) not in (3, 5) or (len(sys.argv) == 5 and sys.argv[3] != "--freigabe"):
        print("ERROR Aufruf: evidence_check.py <bericht.json> <erzeugnis> [--freigabe <version>]")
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
        offen = [p for p in b["obligations"] if p["status"] != "PASS" and p["enforcement"] != "information"]
        if offen:
            print("GESPERRT " + ", ".join("%s %s" % (p["status"], p["id"]) for p in offen))
            return 1
    print("OK", ist)
    return 0


if __name__ == "__main__":
    sys.exit(main())
