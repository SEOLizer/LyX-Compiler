#!/usr/bin/env python3
"""Erzeugt references/ktd-rules.json und references/terminology.json
mechanisch aus den archivierten Rohquellen unter references/source/.

Es gibt genau eine Regelquelle: die DokuWiki-Rohexporte der KTD-Spezifikation
(https://doc.seolizer.de/kontrolliertes_technisches_deutsch). Die JSON-Dateien
sind davon abgeleitet und werden nie von Hand gepflegt. Der Test
`tests/test_ktd_skill.py` erzeugt sie neu und vergleicht.

Aufruf:  python3 -I build_rules.py [--check]
  --check   schreibt nichts, meldet Abweichung mit Exitcode 1
"""
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REF = os.path.join(HERE, "..", "references")
SRC = os.path.join(REF, "source")

SPEC_VERSION = "0.2"
SPEC_STATUS = "Arbeitsentwurf, ohne normativen Status, nicht freigegeben"

# Zu allgemeine deutsche Wörter: als „prüfbedürftige Alternative“ im Wörterbuch,
# aber ohne automatischen Treffer (Fehlalarme überwögen, KTD-019).
UNMATCHED_ALTERNATIVES = {"Recht", "aus", "an", "aktiv", "erreichbar", "Link"}

# Geschützte Eigennamen dieses Projekts (CLAUDE.md, docs/sprachen-und-toolchain.md).
PROJECT_PROTECTED = ["Lyx", "lyxc", "LyxOS", "aurum", "Claude Code", "KTD"]

GROUPS = {  # Abschnitt im Katalog -> (Kennung, Kurzname)
    "3.1": "satzbau", "3.2": "wortwahl", "3.3": "grammatik",
    "3.4": "technische-begriffe", "3.5": "handlungsanweisungen",
    "3.6": "warnhinweise", "3.7": "aufbau-formatierung",
    "3.8": "bedingungen-mengen", "3.9": "software-oberflaeche",
    "3.10": "lernen-erklaeren", "3.11": "terminologiepflege",
    "3.12": "pruefung-freigabe", "3.13": "zusammenhang-bedeutung",
}
# Profil-Zuordnung nach Spezifikation Kapitel 4.
GROUP_PROFILES = {
    "software-oberflaeche": ["KTD-SOFT", "KTD-LEARN"],
    "lernen-erklaeren": ["KTD-LEARN"],
}
ALL_PROFILES = ["KTD-TECH", "KTD-SOFT", "KTD-LEARN"]


def clean(cell):
    cell = cell.replace("\\\\", "\n")
    cell = re.sub(r"''(.*?)''", r"\1", cell)
    cell = re.sub(r"\*\*(.*?)\*\*", r"\1", cell)
    cell = re.sub(r"\[\[[^|\]]*\|([^\]]*)\]\]", r"\1", cell)
    return cell.strip()


def parse_catalog(text):
    rules, group = [], None
    for line in text.split("\n"):
        m = re.match(r"^====\s*(3\.\d+)\s+(.*?)\s*====\s*$", line)
        if m:
            group = (m.group(1), GROUPS[m.group(1)], m.group(2))
            continue
        if not line.startswith("| KTD-"):
            continue
        cells = [clean(c) for c in line.strip().strip("|").split("|")]
        if len(cells) != 7:
            raise ValueError("Regelzeile ohne 7 Spalten: " + line[:80])
        rid, level, methods, rule, bad, good, reason = cells
        rules.append({
            "id": rid,
            "version": SPEC_VERSION,
            "group": group[1],
            "group_title": group[2],
            "section": group[0],
            "level": level,
            "methods": methods.split("/"),
            "scope": GROUP_PROFILES.get(group[1], ALL_PROFILES),
            "text": rule,
            "bad": bad,
            "good": good,
            "reason": reason,
        })
    return rules


def split_alts(cell):
    return [a.strip() for a in cell.split(",") if a.strip()]


def parse_terms(text):
    kinds = {"Handlungen": "verb", "Gegenstände und Konzepte": "noun",
             "Bedienelemente": "ui", "Zustände": "state",
             "Mehrdeutige Wörter": "ambiguous"}
    kind, entries, n = None, [], 0
    for line in text.split("\n"):
        m = re.match(r"^===\s*(.*?)\s*===\s*$", line)
        if m:
            kind = kinds.get(m.group(1))
            continue
        if kind is None or not line.startswith("| "):
            continue
        cells = [clean(c) for c in line.strip().strip("|").split("|")]
        if len(cells) != 3:
            continue
        n += 1
        term, meaning, alts = cells
        e = {"id": "TERM-%04d" % n, "kind": kind, "concept": meaning}
        if kind == "ambiguous":
            e.update(term=term, confusable_with=split_alts(alts))
        else:
            e.update(preferred=term, alternatives=[
                {"term": a, "status": "bedingt",
                 "match": a not in UNMATCHED_ALTERNATIVES,
                 "context": "prüfbedürftig; zulässig als Zitat, Produktbezeichnung "
                            "oder eingeführter Fachjargon der Zielgruppe"}
                for a in split_alts(alts)])
        e["status"] = "bevorzugt" if kind != "ambiguous" else "unbekannt"
        e["review"] = "Vorschlag aus KTD 0.2 §5.2, fachliche Freigabe ausstehend"
        entries.append(e)
    return entries


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def build():
    with open(os.path.join(SRC, "regelkatalog.dokuwiki.txt"), encoding="utf-8") as f:
        rules = parse_catalog(f.read())
    with open(os.path.join(SRC, "woerterbuch.dokuwiki.txt"), encoding="utf-8") as f:
        terms = parse_terms(f.read())
    meta = {
        "spec": "Kontrolliertes Technisches Deutsch (KTD)",
        "version": SPEC_VERSION,
        "status": SPEC_STATUS,
        "source": "https://doc.seolizer.de/kontrolliertes_technisches_deutsch",
        "retrieved": "2026-12-16",
        "source_sha256": {n: sha(os.path.join(SRC, n)) for n in
                          ("regelkatalog.dokuwiki.txt", "woerterbuch.dokuwiki.txt")},
        "generated_by": "scripts/build_rules.py (nicht von Hand ändern)",
    }
    return (
        {"meta": meta, "levels": ["MUSS", "SOLL", "DARF", "DARF NICHT"],
         "note_levels": "Der Katalog 0.2 enthält nur MUSS und SOLL; die übrigen "
                        "Stufen stammen aus dem Konformitätsmodell (Kapitel 2).",
         "rules": rules},
        {"meta": meta, "protected_names": PROJECT_PROTECTED, "terms": terms},
    )


def dump(obj):
    return json.dumps(obj, ensure_ascii=False, indent=1) + "\n"


def main(argv):
    rules, terms = build()
    out = {"ktd-rules.json": dump(rules), "terminology.json": dump(terms)}
    bad = 0
    for name, content in out.items():
        path = os.path.join(REF, name)
        if "--check" in argv:
            cur = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
            if cur != content:
                print("ABWEICHUNG:", name)
                bad = 1
        else:
            with open(path, "w", encoding="utf-8") as f:
                f.write(content)
            print("geschrieben:", name)
    print("Regeln:", len(rules["rules"]), "Einträge:", len(terms["terms"]))
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
