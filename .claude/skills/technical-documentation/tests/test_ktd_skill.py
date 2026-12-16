#!/usr/bin/env python3
"""Tests für den Skill technical-documentation und den KTD-Prüfer.

Aufruf:  python3 -I tests/test_ktd_skill.py        (aus dem Skill-Verzeichnis)
Das Repo-Ziel tests/ktd_skill_test.sh ruft es unter ulimit -v auf.
"""
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SKILL = os.path.normpath(os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(SKILL, "scripts"))
import check_documentation as cd  # noqa: E402

CLI = os.path.join(SKILL, "scripts", "check_documentation.py")
RULES = cd.Rules()
CASES = json.load(open(os.path.join(HERE, "cases.json"), encoding="utf-8"))["cases"]


def check_text(text, profile="KTD-SOFT", rules=RULES):
    doc = cd.Doc(text, "t.md", rules.protected_names)
    kept, supp = cd.Checker(doc, rules, profile).run()
    return doc, kept, supp


def run_cli(*args):
    p = subprocess.run([sys.executable, "-I", CLI] + list(args), capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


class RuleSource(unittest.TestCase):
    def test_135_rules_contiguous(self):
        ids = list(RULES.rules)
        self.assertEqual(ids, ["KTD-%03d" % i for i in range(1, 136)])

    def test_levels_and_methods_valid(self):
        for r in RULES.rules.values():
            self.assertIn(r["level"], ("MUSS", "SOLL"))
            self.assertTrue(set(r["methods"]) <= {"D", "H", "R"}, r["id"])

    def test_pasted_json_fragment_matches(self):
        # Ausschnitt aus der Nutzernachricht (KTD-124 bis KTD-135), unabhängig vom Wiki-Export
        frag = {"KTD-124": ("SOLL", "H/R"), "KTD-125": ("MUSS", "R"), "KTD-126": ("SOLL", "D/H/R"),
                "KTD-127": ("MUSS", "R"), "KTD-128": ("MUSS", "R"), "KTD-129": ("MUSS", "R"),
                "KTD-130": ("MUSS", "D/R"), "KTD-131": ("MUSS", "D/R"), "KTD-132": ("SOLL", "H/R"),
                "KTD-133": ("MUSS", "R"), "KTD-134": ("MUSS", "D/R"), "KTD-135": ("MUSS", "D/R")}
        for rid, (lvl, meth) in frag.items():
            r = RULES.rules[rid]
            self.assertEqual((r["level"], "/".join(r["methods"])), (lvl, meth), rid)

    def test_source_hashes(self):
        src = os.path.join(SKILL, "references", "source")
        for line in open(os.path.join(src, "SHA256SUMS")):
            h, name = line.split()
            self.assertEqual(hashlib.sha256(open(os.path.join(src, name), "rb").read()).hexdigest(), h, name)

    def test_generated_files_in_sync(self):
        p = subprocess.run([sys.executable, "-I", os.path.join(SKILL, "scripts", "build_rules.py"), "--check"],
                           capture_output=True, text=True)
        self.assertEqual(p.returncode, 0, p.stdout)

    def test_automation_ids_exist_and_have_cases(self):
        for rid, a in RULES.auto.items():
            self.assertIn(rid, RULES.rules)
            for k in ("checked", "unchecked", "false_positives", "result", "verification"):
                self.assertTrue(a.get(k), rid + " " + k)
        for rid in RULES.na:
            self.assertIn(rid, RULES.rules)
        # KTD-119: positive, negative und mehrdeutiger Fall je automatischer Check-Regel
        for rid, a in RULES.auto.items():
            if a.get("compare") or rid == "KTD-106":
                continue
            kinds = {c["case"] for c in CASES if c["rule"] == rid}
            self.assertTrue({"pos", "neg"} <= kinds, "%s: Fälle %s" % (rid, kinds))
        for rid in ("KTD-004", "KTD-006", "KTD-007", "KTD-012", "KTD-017", "KTD-036", "KTD-042",
                    "KTD-051", "KTD-074", "KTD-098"):
            self.assertIn("ambig", {c["case"] for c in CASES if c["rule"] == rid}, rid)

    def test_coverage_markdown_in_sync(self):
        p = os.path.join(SKILL, "references", "checker-coverage.md")
        self.assertEqual(open(p, encoding="utf-8").read(), cd.coverage_markdown(RULES))


class Cases(unittest.TestCase):
    def test_all_cases(self):
        for c in CASES:
            with self.subTest(c["id"]):
                _, kept, supp = check_text(c["text"], c["profile"])
                found = {f.rule_id for f in kept}
                for r in c["expected"]:
                    self.assertIn(r, found, "%s fehlt, gefunden %s" % (r, sorted(found)))
                for r in c["forbidden"]:
                    self.assertNotIn(r, found, "%s unerwartet" % r)
                self.assertEqual(sorted({f.rule_id for f, _ in supp}), sorted(c.get("suppressed", [])))


class Protected(unittest.TestCase):
    TEXT = ("Öffnen Sie `src/std/alloc.lyx` und prüfen Sie lyxc.\n\n```bash\nrm -rf build_dir  # Account\n```\n\n"
            "Siehe https://example.org/Account/pfad_x und die Meldung „Account gesperrt“.\n")

    def test_masking_keeps_length_and_newlines(self):
        doc = cd.Doc(self.TEXT, "t.md", RULES.protected_names)
        self.assertEqual(len(doc.masked), len(doc.text))
        self.assertEqual([i for i, c in enumerate(doc.text) if c == "\n"],
                         [i for i, c in enumerate(doc.masked) if c == "\n"])

    def test_no_findings_inside_protected(self):
        _, kept, _ = check_text(self.TEXT.replace("rm -rf build_dir", "echo hallo"))
        self.assertEqual([f for f in kept if f.rule_id in ("KTD-012", "KTD-020", "KTD-017", "KTD-036")], [])

    def test_checker_never_modifies_file(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "a.md")
            open(p, "w", encoding="utf-8").write(self.TEXT)
            before = open(p, "rb").read()
            run_cli("check", p)
            self.assertEqual(open(p, "rb").read(), before)

    def test_protected_tokens_count_as_one(self):
        doc = cd.Doc("1. Führen Sie `git commit -m \"a b c d e f g h i j k l m n o p\"` aus.\n", "t.md")
        self.assertEqual(len(cd.tokens(doc.masked.split(". ", 1)[1])), 4)

    def test_hyphen_word_and_numbers_tokens(self):
        self.assertEqual(cd.tokens("Ein-/Ausgabe 3,5 Sekunden"), ["Ein", "Ausgabe", "3,5", "Sekunden"])
        self.assertEqual(cd.tokens("Mehr-Wort-Begriff 12"), ["Mehr-Wort-Begriff", "12"])


class Compare(unittest.TestCase):
    def cmp(self, a, b):
        o = cd.Doc(a, "o.md", RULES.protected_names)
        r = cd.Doc(b, "r.md", RULES.protected_names)
        return {f.rule_id: f for f in cd.compare_docs(o, r, RULES, "KTD-SOFT")}

    def test_spec_8_3_cases(self):
        self.assertIn("KTD-123", self.cmp("Wenn die Prüfung fehlschlägt, stoppen Sie den Export.",
                                          "Die Prüfung schlägt fehl. Stoppen Sie den Export."))
        self.assertIn("KTD-133", self.cmp("Sie können den Titel ändern.", "Sie müssen den Titel ändern."))
        self.assertIn("KTD-134", self.cmp("Warten Sie höchstens 10 Sekunden.", "Warten Sie mindestens 10 Sekunden."))
        # Verbwechsel erkennt kein Merkmalsvergleich: bleibt redaktionell offen (KTD-127)
        self.assertEqual(self.cmp("Stoppen Sie den Dienst.", "Halten Sie den Dienst an."), {})
        self.assertEqual(self.cmp("Öffnen Sie die Datei. Prüfen Sie die Datei.",
                                  "Öffnen Sie die Datei. Prüfen Sie ihren Inhalt."), {})

    def test_negation_and_safety_loss(self):
        r = self.cmp("Warnung: Löschen Sie nicht den Ordner.", "Löschen Sie den Ordner.")
        self.assertIn("KTD-027", r)
        self.assertIn("KTD-055", r)
        self.assertIn("KTD-117", r["KTD-055"].message)
        self.assertIn("KTD-130", r)

    def test_protected_change_is_error(self):
        r = self.cmp("Starten Sie:\n\n```bash\nmake bootstrap\n```\n", "Starten Sie:\n\n```bash\nmake clean\n```\n")
        self.assertEqual(r["KTD-115"].status, "error")

    def test_protected_unchanged_prose_changed(self):
        r = self.cmp("Starten Sie `make bootstrap` bitte.", "Bitte starten Sie `make bootstrap`.")
        self.assertNotIn("KTD-115", r)

    def test_identical_has_no_findings(self):
        self.assertEqual(self.cmp("Öffnen Sie die Datei.", "Öffnen Sie die Datei."), {})


class Report(unittest.TestCase):
    def report(self, text, profile="KTD-SOFT", lang="auto"):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "a.md")
            open(p, "w", encoding="utf-8").write(text)
            return cd.run_check(p, RULES, profile, lang)

    def test_finding_fields_per_spec_6_1(self):
        rep = self.report("1. Löschen Sie den Ordner temp.\n")
        f = rep["findings"][0]
        for k in ("rule_id", "profile", "rule_version", "text_id", "start", "end", "status",
                  "verification", "message", "suggestion", "line", "column", "file"):
            self.assertIn(k, f)
        self.assertEqual(f["rule_version"], "0.2")
        self.assertIn(f["status"], ("error", "warning", "note"))

    def test_positions_are_codepoints(self):
        text = "Äöü Ünicode 😀 Der Account.\n"
        rep = self.report(text)
        f = next(x for x in rep["findings"] if x["rule_id"] == "KTD-012")
        self.assertEqual(text[f["start"]:f["end"]], "Account")

    def test_never_claims_full_conformance(self):
        rep = self.report("Öffnen Sie die Datei.\n")
        self.assertEqual(rep["release_gate"], "Fachprüfung offen")
        self.assertIn("Keine vollständige KTD-Konformität", rep["conformance_statement"])
        states = {r["rule_id"]: r for r in rep["rules"]}
        self.assertEqual(states["KTD-043"]["state"], "open")     # nur R: nie „Bestanden“
        self.assertEqual(states["KTD-006"]["state"], "pass")
        self.assertTrue(states["KTD-006"]["reason"].startswith("Nur der automatisch"))

    def test_not_applicable_has_reason_and_profile_scope(self):
        rep = self.report("Öffnen Sie die Datei.\n", "KTD-SOFT")
        states = {r["rule_id"]: r for r in rep["rules"]}
        self.assertEqual(states["KTD-091"]["state"], "not_applicable")   # LEARN-Regel
        self.assertEqual(states["KTD-081"]["state"], "open")             # SOFT-Regel
        rep = self.report("Öffnen Sie die Datei.\n", "KTD-TECH")
        self.assertEqual({r["rule_id"]: r for r in rep["rules"]}["KTD-081"]["state"], "not_applicable")
        for r in rep["rules"]:
            if r["state"] == "not_applicable":
                self.assertTrue(r["reason"])

    def test_error_blocks_release(self):
        o = cd.Doc("`a`", "o.md", RULES.protected_names)
        r = cd.Doc("`b`", "r.md", RULES.protected_names)
        rep = cd.build_report(r, RULES, "KTD-SOFT", cd.compare_docs(o, r, RULES, "KTD-SOFT"), [], "de", "compare")
        self.assertEqual(rep["release_gate"], "Überarbeitung erforderlich")
        self.assertEqual(rep["exit_code"], 1)

    def test_english_text_gets_no_ktd_statement(self):
        rep = self.report("Open the file and check that the service is running with the new settings.\n")
        self.assertEqual(rep["language"], "en")
        self.assertEqual(rep["findings"], [])
        self.assertTrue(all(r["state"] == "not_applicable" for r in rep["rules"]))

    def test_exception_listed_not_dropped(self):
        rep = self.report(next(c["text"] for c in CASES if c["id"] == "TC-006-03"))
        self.assertEqual(rep["summary"]["suppressed"], 1)
        self.assertEqual(rep["exceptions"][0]["owner"], "Redaktion")

    def test_text_format_mentions_coverage(self):
        out = cd.format_text(self.report("1. Löschen Sie den Ordner temp.\n"))
        self.assertIn("Abdeckung:", out)
        self.assertIn("KTD-051", out)


class Cli(unittest.TestCase):
    def test_exit_codes(self):
        with tempfile.TemporaryDirectory() as d:
            a, b = os.path.join(d, "a.md"), os.path.join(d, "b.md")
            open(a, "w").write("```\nx = 1\n```\n")
            open(b, "w").write("```\nx = 2\n```\n")
            self.assertEqual(run_cli("check", a)[0], 0)
            self.assertEqual(run_cli("compare", a, a)[0], 0)
            self.assertEqual(run_cli("compare", a, b)[0], 1)
            self.assertEqual(run_cli("check", os.path.join(d, "fehlt.md"))[0], 2)

    def test_json_output_parses(self):
        with tempfile.TemporaryDirectory() as d:
            a = os.path.join(d, "a.md")
            open(a, "w").write("Öffnen Sie die Datei.\n")
            rc, out, _ = run_cli("check", a, "--format", "json")
            self.assertEqual(rc, 0)
            self.assertEqual(json.loads(out)["ktd"]["version"], "0.2")

    def test_dictionary_validate(self):
        ref = os.path.join(SKILL, "references", "terminology.json")
        self.assertEqual(run_cli("dictionary", "validate", ref)[0], 0)
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "t.json")
            json.dump({"meta": {}, "terms": [{"id": "X", "status": "kaputt"}]}, open(p, "w"))
            self.assertEqual(run_cli("dictionary", "validate", p)[0], 1)

    def test_blocked_term_from_project_dictionary(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "t.json")
            json.dump({"meta": {"version": "p1"}, "protected_names": [], "terms": [
                {"id": "P-1", "kind": "noun", "concept": "x", "preferred": "Kennwort", "status": "bevorzugt",
                 "alternatives": [{"term": "Passwort", "status": "gesperrt", "match": True}]}]}, open(p, "w"))
            rules = cd.Rules(p)
            _, kept, _ = check_text("Geben Sie das Passwort ein.\n", rules=rules)
            self.assertIn("KTD-106", {f.rule_id for f in kept})
            self.assertIn("projekteigen", rules.terminology_version)


class SkillPackage(unittest.TestCase):
    def frontmatter(self):
        t = open(os.path.join(SKILL, "SKILL.md"), encoding="utf-8").read()
        m = re.match(r"^---\n(.*?)\n---\n", t, re.S)
        self.assertTrue(m, "Frontmatter fehlt")
        fm = {}
        for line in m.group(1).split("\n"):
            k, _, v = line.partition(":")
            fm[k.strip()] = v.strip()
        return fm, t

    def test_frontmatter_valid(self):
        fm, _ = self.frontmatter()
        self.assertEqual(fm["name"], "technical-documentation")
        self.assertRegex(fm["name"], r"^[a-z0-9-]{1,64}$")
        self.assertTrue(0 < len(fm["description"]) <= 1024, len(fm["description"]))
        for kw in ("README", "Dokumentation", "documentation", "Installationsanleitung", "user guide",
                   "developer guide", "documentation review", "technical writing", "Release Notes"):
            self.assertIn(kw.lower(), fm["description"].lower(), kw)

    def test_referenced_files_exist(self):
        _, t = self.frontmatter()
        refs = set(re.findall(r"`((?:references|templates|scripts|tests)/[\w./-]+)`", t))
        self.assertTrue(refs)
        for r in refs:
            self.assertTrue(os.path.exists(os.path.join(SKILL, r)), r)

    def test_templates_exist_and_are_error_free(self):
        for n in ("readme", "installation", "user-guide", "developer-guide", "troubleshooting",
                  "learning-material", "review-report"):
            p = os.path.join(SKILL, "templates", n + ".md")
            self.assertTrue(os.path.exists(p), n)
            rep = cd.run_check(p, RULES, "KTD-LEARN" if n == "learning-material" else "KTD-SOFT", "de")
            self.assertEqual(rep["summary"]["errors"], 0, n)

    def test_skill_md_is_short(self):
        _, t = self.frontmatter()
        self.assertLess(len(t.split("\n")), 200)

    def test_own_prose_has_no_unexplained_warnings(self):
        # Eigenprobe: SKILL.md und Prozessdokument bestehen die Prüfung ohne Warnungen der D-Regeln
        for rel in ("SKILL.md", "references/review-process.md"):
            rep = cd.run_check(os.path.join(SKILL, rel), RULES, "KTD-SOFT", "de")
            bad = [f for f in rep["findings"] if f["status"] in ("error", "warning")]
            self.assertEqual(bad, [], rel + ": " + json.dumps(bad[:3], ensure_ascii=False))


if __name__ == "__main__":
    unittest.main(verbosity=1)
