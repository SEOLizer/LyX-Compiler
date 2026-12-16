#!/usr/bin/env python3
"""KTD-Prüfer für Markdown-Dokumentation (Skill technical-documentation).

Prüft die deterministisch und heuristisch prüfbaren Teile der KTD-Regeln
(Spezifikation 0.2, Arbeitsentwurf) und meldet seine tatsächliche
Prüfabdeckung. Er verändert nie eine Datei.

  check_documentation.py check DATEI... [--profile KTD-SOFT] [--format text|json]
  check_documentation.py compare ORIGINAL ÜBERARBEITET [--profile ...]
  check_documentation.py coverage [--markdown]
  check_documentation.py dictionary validate DATEI

Exitcodes (Spezifikation 7.2): 0 keine bestätigten Fehler im geprüften
Umfang, 1 mindestens ein bestätigter MUSS-Verstoß, 2 technischer Fehler.
Nur Python 3 Standardbibliothek. Geschützte Bereiche (Code, URLs, Kennungen)
werden maskiert und nie verändert.
"""
import argparse
import collections
import datetime
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REF = os.path.normpath(os.path.join(HERE, "..", "references"))
TOOL_VERSION = "1.0.0"
PROFILES = ("KTD-TECH", "KTD-SOFT", "KTD-LEARN")
MASK = "\ue000"
STATE_DE = {"pass": "Bestanden", "error": "Fehler", "warning": "Warnung",
            "note": "Hinweis", "open": "Offen", "not_applicable": "Nicht anwendbar"}
VERIF_DE = {"deterministic": "deterministisch", "heuristic": "heuristisch",
            "editorial": "redaktionell"}

KNOWN_ABBREVIATIONS = {
    "API", "CLI", "CPU", "CSV", "CI", "DNS", "GUI", "HTML", "HTTP", "HTTPS", "ID",
    "IDE", "IP", "JSON", "OS", "PDF", "RAM", "SQL", "SSH", "TCP", "TLS", "URL",
    "USB", "UTF", "XML", "ASCII", "MUSS", "SOLL", "DARF", "NICHT", "TODO",
}
ABBREV_SPLIT = re.compile(r"(?:z\. ?B\.|d\. ?h\.|u\. ?a\.|bzw\.|ca\.|ggf\.|usw\.|vgl\.|"
                          r"Nr\.|Abs\.|etc\.|s\. ?o\.|u\. ?U\.|inkl\.|evtl\.|z\. ?T\.|"
                          r"Kap\.|Abb\.|Tab\.|max\.|min\.)$")
SUBORDINATORS = re.compile(r"\b(?:wenn|falls|sobald|weil|dass|damit|obwohl|während|"
                           r"bevor|nachdem|solange|sofern|indem|ob)\b", re.I)
RELATIVE = re.compile(r",\s+(?:der|die|das|den|dem|dessen|welche[rsmn]?)\b")
CONDITION = r"(?:wenn|falls|sobald|sofern)"
DANGER_TEXT = re.compile(r"\b(?:lösch\w*|formatier\w*|überschreib\w*|zurücksetz\w*|"
                         r"deinstalli\w*|vernichte\w*)\b", re.I)
DANGER_RESET = re.compile(r"\bsetz\w*\b[^.!?\n]{0,60}\bzurück\b", re.I)
DANGER_CODE = re.compile(r"rm\s+-[a-z]*r[a-z]*f|rm\s+-[a-z]*f[a-z]*r|DROP\s+(?:TABLE|DATABASE)|"
                         r"--force\b|git\s+reset\s+--hard|\bmkfs\b|\bdd\s+if=|DELETE\s+FROM|"
                         r"git\s+clean\s+-[a-z]*f|TRUNCATE\s+TABLE", re.I)
WARN_WORD = re.compile(r"\b(?:Warnung|Achtung|Vorsicht|Gefahr|WARNING|CAUTION|DANGER)\b|⚠|"
                       r"\[!(?:WARNING|CAUTION|IMPORTANT)\]|!!!\s*(?:warning|danger)", re.I)
DATA_LOSS = re.compile(r"Datenverlust|unwiderruflich|nicht rückgängig|geht verloren|"
                       r"gehen verloren|dauerhaft", re.I)
UNITS = ("s", "ms", "sek", "sekunde", "sekunden", "minute", "minuten", "min", "stunde",
         "stunden", "h", "tag", "tage", "tagen", "woche", "wochen", "monat", "monate",
         "monaten", "byte", "bytes", "kb", "mb", "gb", "tb", "kib", "mib", "gib", "bit",
         "%", "prozent", "zeichen", "zeile", "zeilen", "mal", "versuch", "versuche",
         "versuchen", "schritt", "schritte", "schritten", "eintrag", "einträge",
         "einträgen", "wort", "wörter", "wörtern", "token", "tokens", "satz", "sätze", "sätzen", "mhz", "ghz", "hz", "px", "pixel", "sekunden.")
CUE_NUM = re.compile(r"\b(?:warte\w*|wartezeit|timeout|zeitüberschreitung|frist|dauer|"
                     r"dauert|intervall|verzögerung|höchstens|mindestens|maximal|minimal|"
                     r"bis zu|größe|länge)\b[^0-9\n.!?]{0,25}?(\d+(?:[.,]\d+)?)(?![\d.,]*\d)",
                     re.I)
IDENT = re.compile(r"(?<![\w`])(?:[\w.-]+/[\w./-]*[\w]|\w+\.(?:md|json|py|lyx|lyu|sh|ini|txt|"
                   r"yml|yaml|toml|c|h|html|css|js|conf|cfg|log)\b|\w+\(\)|[A-Za-z]+_[\w]+)")
SHELL_LINE = re.compile(r"^\s{0,3}(?:\$ |(?:git|make|sudo|apt|npm|pip|cd|rm|curl|docker|"
                        r"systemctl|python3|bash|chmod|chown)\s+\S)")

# ---------------------------------------------------------------- Laden


def load_json(name):
    with open(os.path.join(REF, name), encoding="utf-8") as f:
        return json.load(f)


class Rules:
    def __init__(self, terminology_path=None):
        data = load_json("ktd-rules.json")
        self.meta = data["meta"]
        self.rules = {r["id"]: r for r in data["rules"]}
        auto = load_json("ktd-automation.json")
        self.auto = auto["implemented"]
        self.na = auto["not_applicable"]
        tpath = terminology_path or os.path.join(REF, "terminology.json")
        with open(tpath, encoding="utf-8") as f:
            self.terms = json.load(f)
        self.terminology_version = "%s (%s)" % (
            self.terms.get("meta", {}).get("version", "?"),
            "projekteigen" if terminology_path else "Startwortschatz 0.2, Vorschlag")
        self.protected_names = self.terms.get("protected_names", [])


# ---------------------------------------------------------------- Dokumentmodell


class Doc:
    """Originaltext, maskierte Fassung gleicher Länge und Zeilentabelle."""

    def __init__(self, text, path="<text>", names=()):
        self.path = path
        self.protected_names = list(names)
        self.text = text
        self.lines = text.split("\n")
        self.line_start = []
        pos = 0
        for ln in self.lines:
            self.line_start.append(pos)
            pos += len(ln) + 1
        self.spans = []          # (start, end, kind)
        self.code_lines = set()  # Zeilen (0-basiert) innerhalb von Codeblöcken
        self.exceptions = []     # Ausnahmekommentare
        self.masked = self._mask()

    def lc(self, pos):
        i = max(0, min(len(self.line_start) - 1, self._line_of(pos)))
        return i + 1, pos - self.line_start[i] + 1

    def _line_of(self, pos):
        lo, hi = 0, len(self.line_start) - 1
        while lo < hi:
            mid = (lo + hi + 1) // 2
            if self.line_start[mid] <= pos:
                lo = mid
            else:
                hi = mid - 1
        return lo

    def _mask(self):
        chars = list(self.text)
        spans = self.spans

        def protect(s, e, kind):
            if e > s:
                spans.append((s, e, kind))
                for i in range(s, e):
                    if chars[i] != "\n":
                        chars[i] = MASK

        # Front Matter
        if self.lines and self.lines[0].strip() == "---":
            for j in range(1, len(self.lines)):
                if self.lines[j].strip() == "---":
                    protect(0, self.line_start[j] + len(self.lines[j]), "frontmatter")
                    self.code_lines.update(range(0, j + 1))
                    break
        # Codeblöcke (``` und ~~~), Zeilenweise
        fence = None
        in_list = False
        for i, ln in enumerate(self.lines):
            st = self.line_start[i]
            m = re.match(r"^\s*(```+|~~~+)", ln)
            if fence:
                protect(st, st + len(ln), "codeblock")
                self.code_lines.add(i)
                if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence):
                    fence = None
                continue
            if m:
                fence = m.group(1)
                protect(st, st + len(ln), "codeblock")
                self.code_lines.add(i)
                continue
            if re.match(r"^\s*(?:[-*+]|\d+[.)])\s", ln):
                in_list = True
            elif not ln.strip():
                pass
            elif not ln.startswith((" ", "\t")):
                in_list = False
            if (not in_list and ln.startswith(("    ", "\t")) and ln.strip()
                    and (i == 0 or not self.lines[i - 1].strip()
                         or (i - 1) in self.code_lines)):
                protect(st, st + len(ln), "codeblock")
                self.code_lines.add(i)
        # Kommentare (Ausnahmen werden vorher ausgelesen)
        for m in re.finditer(r"<!--(.*?)-->", self.text, re.S):
            self._read_exception(m)
            protect(m.start(), m.end(), "comment")
        # Inline-Code, URLs, Linkziele, HTML-Tags, Platzhalter
        t = "".join(chars)
        for m in re.finditer(r"(`+)(?!`)(.+?)(?<!`)\1(?!`)", t):
            protect(m.start(), m.end(), "inline")
        t = "".join(chars)
        for m in re.finditer(r"https?://[^\s)>\]]+|\]\([^)\s]*\)|<[A-Za-z/][^>\n]*>", t):
            protect(m.start(), m.end(), "url")
        t = "".join(chars)
        for m in re.finditer(r"„[^„“\n]{1,200}“|\"[^\"\n]{1,200}\"", t):
            protect(m.start(), m.end(), "quote")
        t = "".join(chars)
        for name in self.protected_names:
            for m in re.finditer(r"(?<![\w-])" + re.escape(name) + r"(?![\w-])", t):
                protect(m.start(), m.end(), "name")
        t = "".join(chars)
        for m in IDENT.finditer(t):
            if MASK not in m.group(0) and "/" not in m.group(0)[:1] \
                    and not re.fullmatch(r"und/oder|oder/und|[A-Za-zÄÖÜäöü]+-?/[A-Za-zÄÖÜäöü]+-?\w*",
                                         m.group(0)):
                protect(m.start(), m.end(), "ident")
        return "".join(chars)

    def _read_exception(self, m):
        body = m.group(1).strip()
        mm = re.match(r"ktd-ausnahme:\s*(.*)$", body, re.S)
        if not mm:
            return
        parts = [p.strip() for p in mm.group(1).split("|")]
        line, _ = self.lc(m.start())
        end_line, _ = self.lc(m.end())
        # gilt für den folgenden Absatz bis zur nächsten Leerzeile
        j = end_line
        while j < len(self.lines) and not self.lines[j].strip():
            j += 1
        k = j
        while k < len(self.lines) and self.lines[k].strip():
            k += 1
        self.exceptions.append({
            "rules": [r.strip() for r in re.split(r"[,\s]+", parts[0]) if r.strip()],
            "reason": parts[1] if len(parts) > 1 else "",
            "owner": parts[2] if len(parts) > 2 else "",
            "until": parts[3] if len(parts) > 3 else "",
            "comment_line": line, "from_line": j + 1, "to_line": k})


# ---------------------------------------------------------------- Segmentierung

TOKEN = re.compile(MASK + r"+|\d+(?:[.,]\d+)*|\w+(?:-\w+)*")


def tokens(s):
    return TOKEN.findall(s)


class Sentence:
    def __init__(self, start, end, kind, block, classification):
        self.start, self.end, self.kind = start, end, kind
        self.block, self.classification = block, classification


def split_sentences(masked, start, end):
    text = masked[start:end]
    out, last = [], 0
    for m in re.finditer(r"[.!?]+(?=\s|$)", text):
        tail = text[max(0, m.start() - 8):m.end()]
        nxt = text[m.end():].lstrip()[:1]
        if ABBREV_SPLIT.search(tail) or (nxt and nxt.islower()):
            continue
        out.append((last, m.end()))
        last = m.end()
    if text[last:].strip():
        out.append((last, len(text)))
    res = []
    for a, b in out:
        seg = text[a:b]
        lead = len(seg) - len(seg.lstrip())
        trail = len(seg.rstrip())
        if seg.strip():
            res.append((start + a + lead, start + a + trail))
    return res


IMPERATIVE = re.compile(r"^(?:Bitte\s+)?[A-ZÄÖÜ]\w+en\s+Sie\b")


def build_sentences(doc):
    """Zerlegt in Blöcke (Absatz, Listenpunkt, Tabelle, Überschrift) und Sätze."""
    sents = []
    blocks = []  # (start, end, btype, number)
    cur = None
    for i, ln in enumerate(doc.lines):
        st = doc.line_start[i]
        en = st + len(ln)
        if i in doc.code_lines or not ln.strip():
            cur = None
            continue
        m_num = re.match(r"^(\s*)(\d+)[.)]\s+", ln)
        m_bul = re.match(r"^(\s*)[-*+]\s+", ln)
        if re.match(r"^\s{0,3}#{1,6}\s", ln):
            blocks.append([st, en, "heading", None])
            cur = None
        elif ln.lstrip().startswith("|"):
            blocks.append([st, en, "table", None])
            cur = None
        elif m_num:
            cur = [st + m_num.end(), en, "step", int(m_num.group(2))]
            blocks.append(cur)
        elif m_bul:
            cur = [st + m_bul.end(), en, "bullet", None]
            blocks.append(cur)
        elif ln.lstrip().startswith(">"):
            q = len(ln) - len(ln.lstrip()) + 1
            if cur and cur[2] == "quote":
                cur[1] = en
            else:
                cur = [st + q, en, "quote", None]
                blocks.append(cur)
        elif cur and cur[2] in ("para", "step", "bullet", "quote") and cur[1] + 1 == st:
            cur[1] = en
        else:
            cur = [st, en, "para", None]
            blocks.append(cur)
    for s, e, bt, _ in blocks:
        if bt in ("heading", "table"):
            continue
        for a, b in split_sentences(doc.masked, s, e):
            seg = doc.masked[a:b]
            if bt == "step":
                kind, cl = "instruction", "nummerierter Schritt"
            elif IMPERATIVE.match(seg):
                kind, cl = "instruction", "Imperativ mit „Sie“ (heuristisch)"
            else:
                kind, cl = "explanation", "Erklärung (heuristisch)"
            sents.append(Sentence(a, b, kind, bt, cl))
    return sents, blocks


# ---------------------------------------------------------------- Befunde


class Finding:
    def __init__(self, rule_id, start, end, status, verification, message,
                 suggestion=None, doc=None, text=None):
        self.rule_id, self.start, self.end = rule_id, start, end
        self.status, self.verification = status, verification
        self.message, self.suggestion = message, suggestion
        self.doc = doc
        self.text = text if text is not None else (doc.text[start:end] if doc else "")

    def to_dict(self, profile, rule_version, text_id):
        line, col = self.doc.lc(self.start) if self.doc else (0, 0)
        return {"rule_id": self.rule_id, "profile": profile, "rule_version": rule_version,
                "text_id": text_id, "file": self.doc.path if self.doc else None,
                "line": line, "column": col, "start": self.start, "end": self.end,
                "status": self.status, "verification": self.verification,
                "message": self.message, "suggestion": self.suggestion,
                "text": self.text[:200], "confirmed": self.status == "error"}


def detect_language(text):
    low = re.findall(r"[a-zäöüß]+", re.sub(r"```.*?```", " ", text, flags=re.S).lower())
    de = sum(low.count(w) for w in ("der", "die", "das", "und", "ist", "nicht", "sie",
                                    "mit", "ein", "eine", "wird", "für", "den", "zu"))
    en = sum(low.count(w) for w in ("the", "and", "is", "not", "you", "with", "this",
                                    "are", "for", "to", "of", "that", "it"))
    return "de" if de >= en or de >= 3 and de * 2 >= en else "en"


# ---------------------------------------------------------------- Prüfungen

class Checker:
    def __init__(self, doc, rules, profile):
        self.doc, self.rules, self.profile = doc, rules, profile
        self.sents, self.blocks = build_sentences(doc)
        self.findings = []

    def add(self, rule_id, start, end, status, verification, msg, sug=None):
        self.findings.append(Finding(rule_id, start, end, status, verification, msg, sug, self.doc))

    # -- Satzbau
    def check_sentences(self):
        for s in self.sents:
            toks = tokens(self.doc.masked[s.start:s.end])
            n = len(toks)
            verif = "deterministic" if s.block == "step" else "heuristic"
            txt = self.doc.masked[s.start:s.end]
            signals = len(SUBORDINATORS.findall(txt)) + len(RELATIVE.findall(txt))
            if s.kind == "instruction" and n > 15:
                self.add("KTD-006", s.start, s.end, "warning", verif,
                         "Anweisung mit %d Token (Schwelle 15; %s). Auf unnötige Länge prüfen." % (n, s.classification))
            if s.kind == "explanation" and n > 20 and s.block != "quote":
                self.add("KTD-007", s.start, s.end, "warning", "heuristic",
                         "Erklärung mit %d Token (Schwelle 20). Auf unnötige Länge prüfen." % n)
            limit = 15 if s.kind == "instruction" else 20
            if n > limit and signals >= 2:
                self.add("KTD-126", s.start, s.end, "note", "heuristic",
                         "Lang (%d Token) und komplex (%d Nebensatzsignale). Teilung erwägen, "
                         "aber Bedingungen, Ausnahmen und Ursache-Wirkung erhalten (KTD-125)." % (n, signals))
            if signals >= 2:
                self.add("KTD-004", s.start, s.end, "warning", "heuristic",
                         "%d Nebensatzsignale im Satz. Verschachtelung prüfen." % signals)
            if s.kind == "instruction":
                m = re.search(r",\s*" + CONDITION + r"\b", txt, re.I)
                if m and not re.match(CONDITION, txt.lstrip(), re.I):
                    self.add("KTD-008", s.start + m.start(), s.end, "note", "heuristic",
                             "Bedingung steht hinter der Handlung. Kurze Bedingung möglichst voranstellen.")
            for m in re.finditer(r"\b(?:sollte|solltest|sollten|könnte|könnten|würde|würden|dürfte|müsste|müssten)\b", txt):
                self.add("KTD-029", s.start + m.start(), s.start + m.end(),
                         "warning" if s.kind == "instruction" else "note", "heuristic",
                         "Konjunktiv „%s“. In Anweisungen direkt formulieren und Pflicht, Empfehlung oder Möglichkeit unterscheiden." % m.group(0))
            m = re.search(r"\b(?:wird|werden|wurde|wurden)\b(?:\W+\w+){0,6}?\W+((?:\w*?ge\w{3,}(?:t|en))|\w{4,}iert)\b", txt)
            if m:
                self.add("KTD-021", s.start + m.start(), s.start + m.end(), "note", "heuristic",
                         "Vorgangspassiv. Aktiv verwenden, wenn der Akteur für das Verständnis wichtig ist.")
            m = re.search(r"\b\w+(?:ung|ation)\b[^.!?\n]{0,50}?\b(?:erfolgt|erfolgen|findet\s+statt|wird\s+vorgenommen|wird\s+durchgeführt)\b", txt)
            if m:
                self.add("KTD-025", s.start + m.start(), s.start + m.end(), "warning", "heuristic",
                         "Nominalisierung mit Funktionsverb. Mit einem Verb ausdrücken (zum Beispiel „Das Programm prüft …“), nur wenn das Programm tatsächlich prüft.")
            if re.search(r"\b(?:kann|können)\b.*\bwerden\b", txt):
                self.add("KTD-028", s.start, s.end, "note", "heuristic",
                         "Möglichkeit im Passiv. Prüfen, ob Möglichkeit, Empfehlung oder Pflicht gemeint ist.")
        for m in re.finditer(r"\(([^()\n]{10,400})\)", self.doc.masked):
            if len(tokens(m.group(1))) > 8:
                self.add("KTD-069", m.start(), m.end(), "warning", "heuristic",
                         "Lange Klammer (%d Token). In einen eigenen Satz überführen." % len(tokens(m.group(1))))

    # -- Wortwahl
    def check_words(self):
        d = self.doc
        text = d.masked
        defined = set()
        for m in re.finditer(r"\(([A-ZÄÖÜ]{2,6})\)|\b([A-ZÄÖÜ]{2,6})\s*\(", text):
            defined.add(m.group(1) or m.group(2))
        seen = set()
        for m in re.finditer(r"(?<![\w-])[A-ZÄÖÜ]{2,6}(?![\w-])", text):
            a = m.group(0)
            if a in defined or a in KNOWN_ABBREVIATIONS or a in seen:
                continue
            ctx = text[max(0, m.start() - 1):m.start()]
            if ctx == "(":
                continue
            seen.add(a)
            self.add("KTD-017", m.start(), m.end(), "warning", "heuristic",
                     "Abkürzung „%s“ ist weder eingeführt noch als bekannt gelistet. Bei der ersten Verwendung einführen." % a)
        for m in re.finditer(r"\b[^\W\d_]{24,}\b", text):
            self.add("KTD-035", m.start(), m.end(), "note", "heuristic",
                     "Sehr langes Kompositum (%d Buchstaben). Lesbarkeit prüfen und gegebenenfalls auflösen, falls es keine offizielle Bezeichnung ist." % len(m.group(0)))
        # Zahlen ohne Einheit
        for m in CUE_NUM.finditer(text):
            after = text[m.end():m.end() + 25]
            w = re.match(r"\s*([^\W\d_]+|%)", after)
            if not w or w.group(1).lower() not in UNITS:
                self.add("KTD-074", m.start(1), m.end(1), "warning", "heuristic",
                         "Messbarer Wert ohne erkennbare Einheit. Einheit nennen.")
        # Terminologie
        used_pref, hits = set(), []
        low_text = text
        for t in self.rules.terms["terms"]:
            if t["kind"] == "ambiguous":
                continue
            pref = t["preferred"]
            stem = self._stem(pref, t["kind"])
            if re.search(r"(?<![\w-])" + stem, low_text):
                used_pref.add(t["id"])
            for a in t.get("alternatives", []):
                if not a.get("match", True):
                    continue
                pat = r"(?<![\w-])" + self._stem(a["term"], t["kind"])
                for m in re.finditer(pat, low_text):
                    hits.append((t, a, m))
        for t, a, m in hits:
            blocked = a.get("status") == "gesperrt"
            if blocked:
                self.add("KTD-106", m.start(), m.end(), "warning", "deterministic",
                         "Gesperrte Benennung „%s“. Ersatz: „%s“." % (a["term"], t["preferred"]))
            elif t["id"] in used_pref:
                self.add("KTD-020", m.start(), m.end(), "warning", "deterministic",
                         "Wechsel zwischen „%s“ und „%s“ für denselben Begriff. Eine Benennung durchgängig verwenden." % (t["preferred"], a["term"]))
            else:
                self.add("KTD-012", m.start(), m.end(), "note", "deterministic",
                         "Prüfbedürftige Alternative „%s“; Wörterbuch bevorzugt „%s“ (nicht freigegeben, nur Vorschlag). Zitate, Produktnamen und eingeführter Fachjargon sind zulässig." % (a["term"], t["preferred"]),
                         t["preferred"])
        amb = {t["term"]: t for t in self.rules.terms["terms"] if t["kind"] == "ambiguous"}
        for w in ("Schlüssel", "Instanz"):
            for m in re.finditer(r"(?<![\w-])" + w + r"(?:s|n)?(?![\w-])", text):
                if w in amb:
                    self.add("KTD-102", m.start(), m.end(), "note", "heuristic",
                             "„%s“ ist mehrdeutig (%s). Mit Zusatz oder Domäne verwenden." % (w, amb[w]["concept"]))
        if re.search(r"(?<![\w-])Anschluss(?![\w-])", text) and re.search(r"(?<![\w-])Port(?:s)?(?![\w-])", text):
            m = re.search(r"(?<![\w-])Port(?:s)?(?![\w-])", text)
            self.add("KTD-102", m.start(), m.end(), "note", "heuristic",
                     "„Anschluss“ (physisch) und „Port“ (Netzwerkdienst) kommen gemeinsam vor. Verwechslung ausschließen.")

    @staticmethod
    def _stem(term, kind):
        if kind == "verb" or (" " not in term and term[:1].islower() and term.endswith("en")):
            base = term[:-2] if term.endswith("en") else term
            return re.escape(base) + r"\w*"
        return re.escape(term) + r"(?:s|es|en|n|e)?(?![\w-])"

    # -- Struktur, Kennzeichnung
    def check_structure(self):
        d = self.doc
        # Nummerierung: aufeinanderfolgende Schritt-Blöcke bilden einen Lauf
        runs, cur = [], []
        for s, e, bt, num in self.blocks:
            if bt == "step":
                cur.append((s, num))
            elif cur:
                runs.append(cur)
                cur = []
        if cur:
            runs.append(cur)
        for run in runs:
            nums = [n for _, n in run]
            if len(nums) > 1 and not all(n == nums[0] for n in nums):
                for (st, n), prev in zip(run[1:], nums[:-1]):
                    if n != prev + 1:
                        self.add("KTD-042", st, self.doc.text.find("\n", st) if "\n" in self.doc.text[st:] else len(self.doc.text), "warning", "deterministic",
                                 "Nummerierung springt von %d auf %d. Schritte mit verbindlicher Reihenfolge lückenlos nummerieren." % (prev, n))
                        break
        for s, e, bt, _ in self.blocks:
            if bt == "bullet":
                m = re.match(r"\s*(?:Zuerst|Danach|Anschließend|Im Anschluss|Als Nächstes|Zum Schluss)\b", d.masked[s:e])
                if m:
                    self.add("KTD-042", s, e, "note", "heuristic",
                             "Reihenfolgewort in einer Aufzählung. Bei verbindlicher Reihenfolge nummerieren.")
        # Befehle ohne Auszeichnung
        for i, ln in enumerate(d.lines):
            if i in d.code_lines:
                continue
            masked_ln = d.masked[d.line_start[i]:d.line_start[i] + len(ln)]
            if SHELL_LINE.match(masked_ln) and not masked_ln.lstrip().startswith(("-", "*", "#", ">", "|")):
                self.add("KTD-040", d.line_start[i], d.line_start[i] + len(ln), "warning", "deterministic",
                         "Zeile sieht wie ein Befehl aus, steht aber nicht in einem Codeblock. Als Code auszeichnen.")
        for s, e, kind in d.spans:
            if kind == "ident":
                self.add("KTD-036", s, e, "note", "deterministic",
                         "Kennung „%s“ bleibt unverändert. Codeformatierung ergänzen, falls das Projekt sie verlangt." % d.text[s:e])

    # -- Warnhinweise
    def check_warnings(self):
        d = self.doc
        text = d.text
        warn_pos = [m.start() for m in WARN_WORD.finditer(text)]

        def lines_before(pos, n=8):
            ln = d.lc(pos)[0] - 1
            lo = max(0, ln - n)
            return d.line_start[lo], pos

        cands = []
        for s in self.sents:
            seg = d.masked[s.start:s.end]
            if s.kind != "instruction":
                continue
            m = DANGER_TEXT.search(seg) or DANGER_RESET.search(seg)
            if m:
                cands.append((s.start + m.start(), s.start + m.end(), "text"))
        for i in sorted(d.code_lines):
            ln = d.lines[i]
            m = DANGER_CODE.search(ln)
            if m:
                cands.append((d.line_start[i] + m.start(), d.line_start[i] + m.end(), "code"))
        done = set()
        for st, en, kind in cands:
            lo, hi = lines_before(st)
            before = any(lo <= p < st for p in warn_pos)
            after = any(st <= p < st + 600 for p in warn_pos)
            key = d.lc(st)[0]
            if key in done:
                continue
            done.add(key)
            loss_ctx = text[lo:en + 200]
            if before:
                loss = DANGER_TEXT.search(d.masked[st:en]) and not DATA_LOSS.search(loss_ctx) and kind == "text"
                if loss:
                    self.add("KTD-088", st, en, "warning", "heuristic",
                             "Löschende Handlung: Die Warnung nennt keinen Datenverlust. Folge und Sicherungsmöglichkeit fachlich klären.")
                continue
            msg = ("Gefährliche Handlung ohne Warnung davor. " if not after else
                   "Die Warnung steht erst hinter der gefährlichen Handlung. ")
            msg += "Gefahr, Folge und fachlich bestätigte Schutzmaßnahme ergänzen lassen (KTD-052 bis KTD-054); nicht erfinden."
            self.add("KTD-051", st, en, "warning", "heuristic", msg)
            if DANGER_TEXT.search(d.masked[st:en]) or kind == "code":
                self.add("KTD-088", st, en, "warning", "heuristic",
                         "Möglicher Datenverlust: vor der Handlung erklären, was verloren geht und ob eine Sicherung möglich ist.")

    # -- Anrede
    def check_address(self):
        if self.profile != "KTD-LEARN":
            return
        t = self.doc.masked
        sie = [m for m in re.finditer(r"\b[A-ZÄÖÜ]\w+en\s+Sie\b|\bIhre[mnrs]?\b|\bIhnen\b|\bIhr\b", t)]
        du = [m for m in re.finditer(r"\b(?:du|dich|dir|dein\w*)\b", t)]
        if sie and du:
            m = du[0]
            self.add("KTD-098", m.start(), m.end(), "warning", "heuristic",
                     "Anrede mischt „Sie“ (%d Stellen) und „du“ (%d Stellen). Eine Form je Dokument festlegen." % (len(sie), len(du)))

    def run(self):
        self.check_sentences()
        self.check_words()
        self.check_structure()
        self.check_warnings()
        self.check_address()
        return self.apply_exceptions()

    # -- Ausnahmen (KTD-118)
    def apply_exceptions(self):
        d, kept, supp = self.doc, [], []
        today = datetime.date.today().isoformat()
        for ex in d.exceptions:
            miss = [k for k, lab in (("reason", "Begründung"), ("owner", "verantwortliche Person"),
                                     ("until", "Ablaufdatum oder Überprüfungstermin")) if not ex[k]]
            pos = d.line_start[ex["comment_line"] - 1]
            if miss:
                self.add("KTD-118", pos, pos + 1, "warning", "deterministic",
                         "Ausnahme unvollständig: es fehlt %s." % ", ".join(
                             {"reason": "Begründung", "owner": "verantwortliche Person",
                              "until": "Ablaufdatum oder Überprüfungstermin"}[k] for k in miss))
            elif re.fullmatch(r"\d{4}-\d{2}-\d{2}", ex["until"]) and ex["until"] < today:
                self.add("KTD-118", pos, pos + 1, "warning", "deterministic",
                         "Ausnahme ist seit %s abgelaufen. Erneut prüfen." % ex["until"])
        for f in self.findings:
            ln = d.lc(f.start)[0]
            ex = next((e for e in d.exceptions if f.rule_id in e["rules"] and e["reason"]
                       and e["from_line"] <= ln <= e["to_line"]
                       and not (re.fullmatch(r"\d{4}-\d{2}-\d{2}", e["until"]) and e["until"] < today)), None)
            if ex and f.rule_id != "KTD-118":
                supp.append((f, ex))
            else:
                kept.append(f)
        kept.sort(key=lambda f: (f.start, f.rule_id))
        self.findings = kept
        return kept, supp


# ---------------------------------------------------------------- Bericht


def rule_states(rules, profile, language, findings, mode="check"):
    by_rule = collections.defaultdict(list)
    for f in findings:
        by_rule[f.rule_id].append(f)
    out = []
    for rid, r in rules.rules.items():
        auto = rules.auto.get(rid)
        base = {"rule_id": rid, "level": r["level"], "methods": r["methods"], "group": r["group"]}
        if language != "de":
            out.append({**base, "state": "not_applicable", "automated": False,
                        "reason": "Text ist nicht deutsch. KTD gilt nur für deutschsprachige Texte; keine Konformitätsaussage."})
        elif profile not in r["scope"]:
            out.append({**base, "state": "not_applicable", "automated": False,
                        "reason": "Regel gehört nicht zum Profil %s (Spezifikation Kapitel 4)." % profile})
        elif rid in rules.na:
            out.append({**base, "state": "not_applicable", "automated": False, "reason": rules.na[rid]})
        elif auto and bool(auto.get("compare")) == (mode == "compare"):
            fs = by_rule.get(rid, [])
            worst = ("error" if any(f.status == "error" for f in fs) else
                     "warning" if any(f.status == "warning" for f in fs) else
                     "note" if fs else "pass")
            editorial = "R" in r["methods"]
            out.append({**base, "state": worst, "automated": True,
                        "verification": auto["verification"], "findings": len(fs),
                        "open_review": editorial,
                        "reason": "Nur der automatisch prüfbare Teil: " + auto["checked"]})
        else:
            why = ("redaktionelle Prüfung erforderlich" if r["methods"] == ["R"]
                   else "keine automatische Prüfung implementiert")
            out.append({**base, "state": "open", "automated": False, "open_review": True,
                        "reason": "Offen: " + why + (" (nur im Modus compare)" if auto else "") + "."})
    return out


def coverage(states):
    c = collections.Counter()
    for s in states:
        if s["state"] == "not_applicable":
            c["not_applicable"] += 1
        elif s["state"] == "open":
            c["open_only"] += 1
        else:
            c["automated"] += 1
            if s.get("open_review"):
                c["automated_with_open_review"] += 1
    c["total"] = len(states)
    return dict(c)


def build_report(doc, rules, profile, findings, suppressed, language, mode="check"):
    states = rule_states(rules, profile, language, findings, mode)
    cov = coverage(states)
    errors = sum(1 for f in findings if f.status == "error")
    warns = sum(1 for f in findings if f.status == "warning")
    notes = sum(1 for f in findings if f.status == "note")
    open_n = cov.get("open_only", 0) + cov.get("automated_with_open_review", 0)
    if language != "de":
        gate = "Keine KTD-Aussage (Sprache nicht deutsch)"
    elif errors:
        gate = "Überarbeitung erforderlich"
    else:
        gate = "Fachprüfung offen"
    ver = rules.meta
    return {
        "tool": "check_documentation.py " + TOOL_VERSION, "mode": mode,
        "file": doc.path, "profile": profile, "language": language,
        "ktd": {"version": ver["version"], "status": ver["status"], "source": ver["source"]},
        "terminology": rules.terminology_version,
        "date": datetime.date.today().isoformat(),
        "tokenization": "Spezifikation 4.1: Wort einschließlich Bindestrich = 1 Token, "
                        "geschützter Bereich = 1 Token, Zahl = 1 Token",
        "positions": "Codepoints, nullbasiert, Ende exklusiv; line/column einsbasiert",
        "findings": [f.to_dict(profile, ver["version"], doc.path) for f in findings],
        "exceptions": [dict(f.to_dict(profile, ver["version"], doc.path), exception=e["reason"],
                            owner=e["owner"], until=e["until"]) for f, e in suppressed],
        "summary": {"errors": errors, "warnings": warns, "notes": notes,
                    "open_rules": open_n, "suppressed": len(suppressed)},
        "coverage": cov, "rules": states,
        "release_gate": gate,
        "conformance_statement": ("Keine vollständige KTD-Konformität festgestellt: %d Regeln benötigen eine "
                                  "redaktionelle oder fachliche Prüfung. Der Prüfer kann keine Freigabe erteilen." % open_n),
        "exit_code": 1 if errors else 0,
    }


def format_text(rep, verbose=False):
    out = ["%s  Profil %s  KTD %s (%s)" % (rep["file"], rep["profile"], rep["ktd"]["version"], rep["ktd"]["status"]),
           "Terminologie: %s · Sprache: %s · Datum: %s" % (rep["terminology"], rep["language"], rep["date"])]
    for f in rep["findings"]:
        out.append("%s:%d:%d %s %s (%s): %s\n    » %s" % (
            f["file"], f["line"], f["column"], f["rule_id"], STATE_DE[f["status"]],
            VERIF_DE[f["verification"]], f["message"], f["text"].replace("\n", " ")[:100]))
        if f["suggestion"]:
            out.append("    Vorschlag: " + f["suggestion"])
    for f in rep["exceptions"]:
        out.append("%s:%d AUSNAHME %s bis %s (%s): %s" % (f["file"], f["line"], f["rule_id"],
                                                         f["until"] or "?", f["owner"] or "?", f["exception"]))
    s, c = rep["summary"], rep["coverage"]
    out.append("")
    out.append("Fehler: %d · Warnungen: %d · Hinweise: %d · unterdrückt (Ausnahme): %d" % (
        s["errors"], s["warnings"], s["notes"], s["suppressed"]))
    out.append("Abdeckung: %d von %d Regeln automatisch geprüft (davon %d mit offenem redaktionellem Anteil); "
               "%d nur redaktionell offen; %d nicht anwendbar." % (
                   c.get("automated", 0), c["total"], c.get("automated_with_open_review", 0),
                   c.get("open_only", 0), c.get("not_applicable", 0)))
    out.append("Freigabestatus: %s" % rep["release_gate"])
    out.append(rep["conformance_statement"])
    if verbose:
        for r in rep["rules"]:
            out.append("  %s %-16s %s" % (r["rule_id"], STATE_DE[r["state"]], r["reason"][:110]))
    return "\n".join(out)


# ---------------------------------------------------------------- Vergleich (Bedeutungswahrung, 6.3)

MODAL = re.compile(r"\b(?:muss|müssen|musst|soll|sollen|sollst|darf|dürfen|darfst|kann|können|kannst)\b", re.I)
NEG = re.compile(r"\b(?:nicht|kein\w*|nie|niemals|nur|ohne)\b", re.I)
COND = re.compile(r"\b(?:wenn|falls|sobald|bevor|nachdem|solange|sofern|außer|es sei denn)\b", re.I)
LOGIC = re.compile(r"\b(?:und|oder)\b", re.I)
LIMIT = re.compile(r"\b(?:höchstens|mindestens|maximal|minimal|mehr als|weniger als|spätestens|frühestens)\b", re.I)
ORDER = re.compile(r"\b(?:zuerst|danach|anschließend|davor|vorher|nachher|zuletzt)\b", re.I)
NUMUNIT = re.compile(r"\d+(?:[.,]\d+)?\s*(?:[^\W\d_]+|%)")
SAFETY = re.compile(r"\b(?:Warnung|Achtung|Vorsicht|Gefahr)\b")


def _bag(rx, s):
    return collections.Counter(m.group(0).lower() for m in rx.finditer(s))


def compare_docs(orig, rev, rules, profile):
    findings = []

    def add(rid, status, verif, msg, pos=0, length=0):
        findings.append(Finding(rid, pos, pos + length, status, verif, msg, None, rev))

    # Geschützte Bereiche (KTD-115, KTD-036)
    def prot(doc):
        return collections.Counter(doc.text[s:e] for s, e, k in doc.spans
                                   if k in ("codeblock", "inline", "url", "ident", "name", "quote"))
    po, pr = prot(orig), prot(rev)
    for item, n in (po - pr).items():
        add("KTD-115", "error", "deterministic",
            "Geschützter Inhalt fehlt oder wurde verändert: %r. Code, Kennungen, URLs und Zitate bleiben unverändert, "
            "außer eine fachliche Korrektur ist geprüft." % item[:80])
    for item, n in (pr - po).items():
        add("KTD-115", "error", "deterministic",
            "Geschützter Inhalt neu oder verändert: %r. Herkunft prüfen." % item[:80])
    mo, mr = orig.masked, rev.masked
    checks = [
        ("KTD-133", MODAL, "Modalverben (Pflicht, Empfehlung, Möglichkeit)"),
        ("KTD-027", NEG, "Verneinungen und Einschränkungen"),
        ("KTD-123", COND, "Bedingungen"),
        ("KTD-071", LOGIC, "„und“ und „oder“"),
        ("KTD-134", LIMIT, "Grenzwörter"),
        ("KTD-134", ORDER, "Zeitfolge"),
        ("KTD-134", NUMUNIT, "Zahlen mit Einheit"),
        ("KTD-055", SAFETY, "Warnwörter"),
    ]
    for rid, rx, label in checks:
        a, b = _bag(rx, mo), _bag(rx, mr)
        lost, gained = a - b, b - a
        if lost or gained:
            msg = "%s verändert: fehlt %s; neu %s. Bedeutungsgleichheit redaktionell bestätigen." % (
                label, dict(lost) or "nichts", dict(gained) or "nichts")
            if rid == "KTD-055" and lost:
                msg += " Sicherheitsrelevant: fachliche Freigabe erforderlich (KTD-117)."
            add(rid, "warning", "deterministic" if rid == "KTD-134" else "heuristic", msg)
    nopos = re.findall(r"\bnur\b", mo, re.I), re.findall(r"\bnur\b", mr, re.I)
    if len(nopos[0]) != len(nopos[1]):
        add("KTD-080", "warning", "heuristic",
            "„nur“ kommt %d-mal im Original und %d-mal in der Überarbeitung vor. Geltungsbereich prüfen." % (len(nopos[0]), len(nopos[1])))
    if any(f.rule_id != "KTD-115" for f in findings):
        add("KTD-130", "note", "heuristic",
            "Mögliche Bedeutungsänderung. Der Merkmalsvergleich ersetzt keine Prüfung; Gleichwertigkeit bestätigt ein Mensch (Spezifikation 6.3).")
    return findings


# ---------------------------------------------------------------- Wörterbuch prüfen


def validate_dictionary(path):
    problems = []
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    seen = set()
    allowed = {"freigegeben", "bevorzugt", "bedingt", "veraltet", "gesperrt", "unbekannt"}
    for t in data.get("terms", []):
        tid = t.get("id")
        if not tid or tid in seen:
            problems.append("KTD-101: Kennung fehlt oder doppelt: %r" % tid)
        seen.add(tid)
        if t.get("status") not in allowed:
            problems.append("%s: Status %r ungültig" % (tid, t.get("status")))
        if not t.get("concept"):
            problems.append("%s KTD-102: Konzept fehlt" % tid)
        for a in t.get("alternatives", []):
            if a.get("status") not in allowed:
                problems.append("%s: Status der Alternative %r ungültig" % (tid, a.get("term")))
            if a.get("status") == "gesperrt" and not (a.get("replacement") or t.get("preferred")):
                problems.append("%s KTD-106: gesperrte Benennung ohne Ersatz" % tid)
        if not (data.get("meta") or {}).get("version"):
            problems.append("KTD-108: Wörterbuchversion fehlt")
    return sorted(set(problems))


# ---------------------------------------------------------------- Abdeckung als Markdown


def coverage_markdown(rules):
    out = ["# Prüfabdeckung des Prüfers", "",
           "Erzeugt mit `check_documentation.py coverage --markdown` aus `references/ktd-automation.json`.",
           "Nicht von Hand ändern. Regeltexte stehen in `references/ktd-rules.json`.", ""]
    for rid in sorted(rules.auto):
        a, r = rules.auto[rid], rules.rules[rid]
        out += ["## %s (%s, %s)" % (rid, r["level"], "/".join(r["methods"])), "",
                "%s" % r["text"], "",
                "- Ergebnis: %s, Verfahren: %s%s" % (STATE_DE[a["result"]], VERIF_DE[a["verification"]],
                                                      ", nur Modus compare" if a.get("compare") else ""),
                "- Geprüft: " + a["checked"], "- Ungeprüft: " + a["unchecked"],
                "- Mögliche Fehlalarme: " + a["false_positives"], ""]
    out += ["## Nicht anwendbar auf Textprüfung", ""]
    for rid in sorted(rules.na):
        out.append("- %s: %s" % (rid, rules.na[rid]))
    return "\n".join(out) + "\n"


# ---------------------------------------------------------------- CLI


def run_check(path, rules, profile, lang):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    doc = Doc(text, path, rules.protected_names)
    language = lang if lang != "auto" else detect_language(text)
    if language == "de":
        kept, supp = Checker(doc, rules, profile).run()
    else:
        kept, supp = [], []
    return build_report(doc, rules, profile, kept, supp, language)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check")
    c.add_argument("files", nargs="+")
    c.add_argument("--profile", default="KTD-SOFT", choices=PROFILES)
    c.add_argument("--format", default="text", choices=("text", "json"))
    c.add_argument("--terminology")
    c.add_argument("--lang", default="auto", choices=("auto", "de", "en"))
    c.add_argument("--verbose", action="store_true")
    k = sub.add_parser("compare")
    k.add_argument("original")
    k.add_argument("revised")
    k.add_argument("--profile", default="KTD-SOFT", choices=PROFILES)
    k.add_argument("--format", default="text", choices=("text", "json"))
    k.add_argument("--terminology")
    v = sub.add_parser("coverage")
    v.add_argument("--markdown", action="store_true")
    d = sub.add_parser("dictionary")
    d.add_argument("action", choices=("validate",))
    d.add_argument("file")
    a = ap.parse_args(argv)
    try:
        if a.cmd == "dictionary":
            problems = validate_dictionary(a.file)
            print("\n".join(problems) or "Wörterbuch gültig.")
            return 1 if problems else 0
        rules = Rules(getattr(a, "terminology", None))
        if a.cmd == "coverage":
            if a.markdown:
                sys.stdout.write(coverage_markdown(rules))
            else:
                print("\n".join("%s %s" % (r, rules.auto[r]["checked"][:100]) for r in sorted(rules.auto)))
            return 0
        if a.cmd == "compare":
            reps = []
            with open(a.original, encoding="utf-8") as f:
                o = Doc(f.read(), a.original, rules.protected_names)
            with open(a.revised, encoding="utf-8") as f:
                r = Doc(f.read(), a.revised, rules.protected_names)
            fs = compare_docs(o, r, rules, a.profile)
            rep = build_report(r, rules, a.profile, fs, [], "de", mode="compare")
            reps.append(rep)
        else:
            reps = [run_check(p, rules, a.profile, a.lang) for p in a.files]
        if a.format == "json":
            print(json.dumps(reps if len(reps) > 1 else reps[0], ensure_ascii=False, indent=1))
        else:
            print("\n\n".join(format_text(x, getattr(a, "verbose", False)) for x in reps))
        return 1 if any(x["exit_code"] for x in reps) else 0
    except (OSError, ValueError, KeyError) as e:
        print("Technischer Fehler: %s" % e, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
