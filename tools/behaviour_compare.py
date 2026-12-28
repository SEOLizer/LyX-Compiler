#!/usr/bin/env python3
"""#3763: begrenzter Verhaltensvergleich (docs/edp-preserve-behaviour.md).

  tools/behaviour_compare.py <quelle.lyx> <referenzen.json> [--lyxc <p>]
      [--std-path <p>] [--json <aus.json>]

Vergleicht je @preserve_behaviour-Funktion den Stand der Quelle mit der
fixierten Referenz (voller Commit plus Artefakthash), und je @portable-Profil
den x86-64-Bau mit dem Bau fuer das Profil (unter qemu).
Urteil je Verpflichtung: FAIL (mit Eingabe), PASS/EXHAUSTIVE (endliche Domaene
vollstaendig), UNPROVEN/TESTED (Stichprobe) oder UNPROVEN mit Grund.
Nie STATIC_PROOF. rc 0 kein FAIL, 1 Abweichung, 2 Werkzeugfehler.
"""
import hashlib
import io
import itertools
import json
import os
import random
import re
import secrets
import shutil
import subprocess
import sys
import tarfile
import tempfile

GRENZE_VOLL = 1 << 16        # hoechstens so viele Eingaben werden aufgezaehlt
STICHPROBE = 400
ABSTUERZE = 40               # je Seite; darueber ist der Vergleich unvollstaendig
FRIST = 120                  # Sekunden je Lauf
TYPEN = {"bool": (0, 1)}
for _n, _b in (("8", 8), ("16", 16), ("32", 32), ("64", 64)):
    TYPEN["int" + _n] = (-(1 << (_b - 1)), (1 << (_b - 1)) - 1)
    TYPEN["uint" + _n] = (0, (1 << (_b - 1)) - 1 if _b == 64 else (1 << _b) - 1)
ERLAUBTE_EFFEKTE = {"konsole", "system.memory.heap", "system.exit"}
def _qemu(n):
    return n + "-static" if shutil.which(n + "-static") else n


ZIELE = {"linux-arm64-aapcs64-v1": ("arm64", _qemu("qemu-aarch64")),
         "linux-riscv64-lp64d-v1": ("riscv64", _qemu("qemu-riscv64"))}
X86 = "linux-x86_64-sysv-v1"
# Die Effekttabelle fuehrt diese als wirkungsfrei, ihr Wert haengt aber am Lauf.
LAUFABHAENGIG = r"Random|RandomSeed|rdrand64|rdseed64|getpid|sys_get\w+|sys_uname"


class Offen(Exception):
    """Der Vergleich ist nicht moeglich: die Verpflichtung bleibt offen."""


def lauf(befehl, **kw):
    return subprocess.run(befehl, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=FRIST, **kw)


def ohne_kommentare(s):
    """Kommentare und Zeichenketten durch Leerzeichen gleicher Laenge ersetzen."""
    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'',
                  lambda m: re.sub(r"[^\n]", " ", m.group(0)), s, flags=re.S)


KNOTEN = re.compile(r"^((?:  )*)\[\d+\] (\S+)(?: '(.*)')?(?: =-?\d+)?$")


class Knoten:
    def __init__(self, art, name):
        self.art, self.name, self.kinder = art, name, []

    def alle(self):
        yield self
        for k in self.kinder:
            yield from k.alle()


def baum(seite):
    """Baum der Quelle aus `lyxc --ast-dump` (#4136: keine Textanalyse)."""
    if seite.ast is not None:
        return seite.ast
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "ast.lyx")
        with open(p, "w", encoding="utf-8") as f:
            f.write(seite.quelle)
        r = lauf([seite.lyxc, "--std-path=" + seite.std, "-I", seite.wo, p, "-o", os.path.join(d, "a"), "--ast-dump"]
                 + seite.schalter, cwd=seite.wo)
    text = r.stdout.decode(errors="replace")
    if "=== PARSER AST ===\n" not in text:
        raise Offen("Syntaxbaum nicht lesbar: " + text[-300:])
    wurzel = Knoten("", None)
    stapel = [wurzel]
    for z in text.split("=== PARSER AST ===\n", 1)[1].split("\n"):
        if z == "=== END AST ===":
            break
        m = KNOTEN.match(z)
        if not m:     # z. B. Zeilenumbruch in einem Namen: nie still abschneiden
            raise Offen("Syntaxbaum nicht lesbar: " + z[:200])
        tiefe = len(m.group(1)) // 2
        if tiefe + 1 > len(stapel):
            raise Offen("Syntaxbaum nicht lesbar: " + z)
        k = Knoten(m.group(2), m.group(3))
        del stapel[tiefe + 1:]
        stapel[tiefe].kinder.append(k)
        stapel.append(k)
    else:
        raise Offen("Syntaxbaum unvollstaendig")
    seite.ast = wurzel
    return wurzel


def modulebene(k):
    """Deklarationen der Modulebene, auch die in @if-Bloecken (beide Zweige)."""
    for d in k.kinder:
        if d.art == "AT_IF":
            for blk in d.kinder:
                if blk.art == "BLOCK":
                    yield from modulebene(blk)
        else:
            yield d


def signatur(seite, name):
    fns = [d for d in modulebene(baum(seite)) if d.art == "FUNC_DECL" and d.name == name]
    if len(fns) != 1:
        raise Offen("Funktion %s nicht eindeutig als freie Funktion gefunden" % name)
    params = []
    rueck = None
    for k in fns[0].kinder:
        if k.art == "PARAM":
            typ = k.kinder[0] if k.kinder else None
            if not typ or typ.art != "TYPE_NAME" or typ.name not in TYPEN or len(k.kinder) != 1:
                raise Offen("Parametertyp nicht vergleichbar: " + k.name)
            params.append((k.name, typ.name))
        elif k.art == "TYPE_NAME":
            rueck = k.name
    if rueck not in TYPEN:
        raise Offen("Rueckgabetyp nicht vergleichbar: %s" % rueck)
    return params


def globale(seite):
    """Modulvariablen; nur Ganzzahl und bool sind beobachtbar."""
    aus = []
    for d in modulebene(baum(seite)):
        if d.art != "VAR_DECL":
            continue
        typ = d.kinder[0] if d.kinder else None
        if not typ or typ.art != "TYPE_NAME" or typ.name not in TYPEN:   # auch: ohne Typangabe
            raise Offen("Modulvariable nicht vergleichbar: " + d.name)
        aus.append(d.name)
    return aus


def huelle_namen(seite, name):
    """Alle Namen in der Funktion und in den von ihr (nach Namen) gerufenen Funktionen der Datei."""
    rumpf = {}
    for k in baum(seite).alle():
        if k.art == "FUNC_DECL":
            rumpf.setdefault(k.name, []).append(k)
    da, rand, namen = {name}, [name], set()
    while rand:
        for f in rumpf.get(rand.pop(), []):
            for k in f.alle():
                if k.name is None:
                    continue
                namen.add(k.name)
                if k.name in rumpf and k.name not in da:
                    da.add(k.name)
                    rand.append(k.name)
    return namen


def domaene(params, angabe):
    bereiche = []
    for name, typ in params:
        lo, hi = TYPEN[typ]
        if name in angabe:
            a, b = angabe[name]
            if not (isinstance(a, int) and isinstance(b, int) and lo <= a <= b <= hi):
                raise Offen("Domaene von %s liegt nicht im Typ %s" % (name, typ))
            lo, hi = a, b
        bereiche.append((lo, hi))
    if set(angabe) - {n for n, _ in params}:
        raise Offen("Domaene nennt unbekannte Parameter")
    groesse = 1
    for lo, hi in bereiche:
        groesse *= hi - lo + 1
    return bereiche, groesse


def eingaben(bereiche, groesse):
    if groesse <= GRENZE_VOLL:
        return list(itertools.product(*[range(lo, hi + 1) for lo, hi in bereiche])), True
    rand = [sorted({v for v in (lo, lo + 1, -1, 0, 1, hi - 1, hi) if lo <= v <= hi}) for lo, hi in bereiche]
    aus = list(itertools.islice(itertools.product(*rand), STICHPROBE))
    z = random.Random(3763)     # fest: derselbe Lauf, dieselben Eingaben
    aus += [tuple(z.randint(lo, hi) for lo, hi in bereiche) for _ in range(STICHPROBE)]
    return aus, False


def literal(v, typ):
    if typ == "bool":
        return "true" if v else "false"
    if v == -(1 << 63):
        return "((0 - 9223372036854775807) - 1) as int64"
    s = str(v) if v >= 0 else "(0 - %d)" % -v
    return "(%s) as %s" % (s, typ)


def harness(quelle, name, params, gl, faelle, voll, bereiche, ab, m):
    """Quelle mit neuem main. Rahmen je Eingabe: m "A <args>" m <Ausgabe> m "R <wert> <global...>" m.
    m ist je Aufruf des Werkzeugs zufaellig: die Funktion kann ihn nicht ausgeben."""
    q = ohne_kommentare(quelle)
    for t in reversed(list(re.finditer(r"\bfn\s+(main)\s*\(", q))):
        quelle = quelle[:t.start(1)] + "main__orig" + quelle[t.end(1):]
    marke = 'PrintStr("%s"); ' % m
    ausgabe = "".join('PrintStr(" "); PrintInt(%s as int64); ' % g for g in gl)

    def aufruf(args, druck):
        return (marke + 'PrintStr("A"); ' + druck + marke + "__r := %s(%s); " % (name, ", ".join(args))
                + marke + 'PrintStr("R "); PrintInt(__r as int64); ' + ausgabe + marke)

    rumpf = ["var __r: int64 := 0;"]
    if voll and params:
        # Schleifen statt Tabelle; die ersten `ab` Eingaben werden uebersprungen.
        rumpf.append("var __n: int64 := 0;")
        for i, (lo, hi) in enumerate(bereiche):
            rumpf.append("var __i%d: int64 := %s;" % (i, literal(lo, "int64")))
        innen = ("if (__n >= %d) { " % ab
                 + aufruf(["__i%d%s" % (i, " != 0" if t == "bool" else " as " + t) for i, (_, t) in enumerate(params)],
                          "".join('PrintStr(" "); PrintInt(__i%d); ' % i for i in range(len(params))))
                 + " } __n := __n + 1;")
        for i in range(len(params) - 1, -1, -1):
            lo, hi = bereiche[i]
            innen = ("__i%d := %s; while (true) { %s if (__i%d == %s) { break; } __i%d := __i%d + 1; }"
                     % (i, literal(lo, "int64"), innen, i, literal(hi, "int64"), i, i))
        rumpf.append(innen)
    else:
        for f in faelle[ab:]:
            druck = 'PrintStr("%s"); ' % "".join(" %d" % v for v in f)
            rumpf.append(aufruf([literal(v, t) for v, (_, t) in zip(f, params)], druck))
    return quelle + "\nfn main(): int64 {\n  " + "\n  ".join(rumpf) + "\n  return 0;\n}\n"


class Seite:
    """Eine Seite des Vergleichs: Quelle, Verzeichnis, Ziel."""

    def __init__(self, lyxc, std, quelle, wo, schalter, ziel=None, qemu=None):
        self.lyxc, self.std, self.quelle, self.wo = lyxc, std, quelle, wo
        self.ziel, self.qemu = ziel, qemu
        self.schalter, self.harness_sha, self.ast = list(schalter), None, None

    def bau(self, text, ziel_datei):
        m = sorted(n for n in huelle_namen(self, self.funktion) if re.fullmatch(LAUFABHAENGIG, n))
        if m:
            raise Offen("nichtdeterministisch: " + m[0])
        # im Arbeitsverzeichnis; -I haelt die Importe neben der Originalquelle gueltig
        p = os.path.join(os.path.dirname(ziel_datei), "vergleich.lyx")
        with open(p, "w", encoding="utf-8") as f:
            f.write(text)
        try:
            b = [self.lyxc, "--std-path=" + self.std, "-I", self.wo, p, "-o", ziel_datei] + self.schalter
            if self.ziel:
                b.append("--target=" + self.ziel)
            r = lauf(b, cwd=self.wo)
            if r.returncode != 0:
                raise Offen("Bau des Vergleichsprogramms gescheitert: " + r.stdout.decode(errors="replace")[-300:])
            if self.harness_sha is None:     # instrumentierter Bau mit eigener Identitaet
                with open(ziel_datei, "rb") as f:
                    self.harness_sha = hashlib.sha256(f.read()).hexdigest()
            e = lauf([self.lyxc, "--std-path=" + self.std, "-I", self.wo] + self.schalter + ["--effects", p], cwd=self.wo)
            m = re.search(r"Effektmenge: \{([^}]*)\}\s*\nEffektergebnis: (\w+)", e.stdout.decode(errors="replace"))
            if not m or m.group(2) != "PASS":
                raise Offen("Effekte nicht bestimmbar (nichtdeterministisch oder offen)")
            fremd = {x.strip() for x in m.group(1).split(",") if x.strip()} - ERLAUBTE_EFFEKTE
            if fremd:
                raise Offen("nichtdeterministisch oder nicht beobachtbar, Effekte: " + ", ".join(sorted(fremd)))
        finally:
            os.remove(p)

    def beobachte(self, name, params, gl, faelle, voll, bereiche, d):
        """Liste (args, ergebnis) je Eingabe; ergebnis = Zeile "R ..." oder ("abbruch", rc)."""
        aus, ab, abbrueche = [], 0, 0
        marke = "@@" + secrets.token_hex(12) + "@@"
        gesamt = len(faelle)
        while ab < gesamt:
            exe = os.path.join(d, "h")
            self.bau(harness(self.quelle, name, params, gl, faelle, voll, bereiche, ab, marke), exe)
            try:
                r = lauf([self.qemu, exe] if self.qemu else [exe], cwd=d)
            except subprocess.TimeoutExpired:
                raise Offen("Zeitueberschreitung beim Lauf")
            vor = len(aus)
            teile = r.stdout.split(marke.encode())
            offen_args, text = None, b""
            for i, z in enumerate(teile):
                if i % 2 == 0:
                    if i % 4 == 2:
                        text = z              # Ausgabe der Funktion selbst, unveraendert
                    elif z:
                        raise Offen("Ausgabe ausserhalb eines Aufrufs")
                elif i % 4 == 1:
                    offen_args = tuple(int(x) for x in z.split()[1:])
                    text = b""
                else:
                    zeile = z.decode("ascii")
                    aus.append((offen_args, (repr(text.decode("latin-1")) + " " if text else "") + zeile))
                    offen_args = None
            if r.returncode == 0 and offen_args is None:
                break
            if offen_args is None:
                raise Offen("Vergleichsprogramm endet mit rc %d ausserhalb eines Aufrufs" % r.returncode)
            aus.append((offen_args, (repr(text.decode("latin-1")) + " " if text else "") + "abbruch rc=%d" % r.returncode))
            ab += len(aus) - vor
            abbrueche += 1
            if abbrueche > ABSTUERZE:
                return aus, False
        return aus, len(aus) == gesamt


def vergleiche(alt, neu, name, angabe):
    alt.funktion = neu.funktion = name
    params = signatur(alt, name)
    if signatur(neu, name) != params:
        return {"status": "FAIL", "evidence_kind": "EXACT_ARTIFACT", "counterexample": "Signatur geaendert"}
    gl = globale(alt)
    if globale(neu) != gl:
        raise Offen("Modulvariablen der Staende unterscheiden sich: nicht vergleichbar")
    bereiche, groesse = domaene(params, angabe)
    faelle, voll = eingaben(bereiche, groesse)
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(os.path.join(d, "a"))
        os.mkdir(os.path.join(d, "n"))
        a, a_ganz = alt.beobachte(name, params, gl, faelle, voll, bereiche, os.path.join(d, "a"))
        os.mkdir(os.path.join(d, "a2"))
        if alt.beobachte(name, params, gl, faelle, voll, bereiche, os.path.join(d, "a2"))[0] != a:
            raise Offen("nichtdeterministisch: zwei Laeufe der Bezugsseite weichen ab")
        n, n_ganz = neu.beobachte(name, params, gl, faelle, voll, bereiche, os.path.join(d, "n"))
    erg = {"domain": {p: list(b) for (p, _), b in zip(params, bereiche)}, "domain_size": groesse,
           "executed": min(len(a), len(n)),
           "observations": ["Rueckgabe", "Ausgabe", "Exit-Code/Signal"] + ["Modulvariable " + g for g in gl],
           "limits": "Reihenfolge fest (aufsteigend), Stichprobe mit Keim 3763, Grenze %d" % GRENZE_VOLL,
           "harness_sha256": [alt.harness_sha, neu.harness_sha],   # instrumentierte Baue
           "counterexample": None}
    for x, y in zip(a, n):
        if x != y:
            erg.update(status="FAIL", evidence_kind="EXHAUSTIVE" if voll else "TESTED",
                       counterexample="%s(%s): Referenz %r, Kandidat %r"
                       % (name, ", ".join(map(str, x[0])), x[1], y[1]))
            return erg
    # Modulvariablen und laufabhaengige Aufrufe importierter Units sieht das
    # Werkzeug nicht: mit import hoechstens TESTED.
    importe = any(d.art == "IMPORT" for x in (alt, neu) for d in modulebene(baum(x)))
    vollstaendig = voll and a_ganz and n_ganz and len(a) == len(n) == groesse and not gl and not importe
    erg.update(status="PASS" if vollstaendig else "UNPROVEN",
               evidence_kind="EXHAUSTIVE" if vollstaendig else "TESTED")
    return erg


def referenz(lyxc, std, eintrag, wurzel, d):
    """Referenzstand auspacken, bauen und gegen den Artefakthash pruefen."""
    soll = {"commit", "source", "artifact_sha256", "compiler_build_id", "options", "reason", "domain"}
    if not isinstance(eintrag, dict) or set(eintrag) - soll or soll - set(eintrag) - {"domain"}:
        raise Offen("Referenz braucht %s" % sorted(soll - {"domain"}))
    if not re.fullmatch(r"[0-9a-f]{40}", str(eintrag["commit"])):
        raise Offen("Referenz braucht die volle Commit-Kennung, kein Branch, Tag oder Kurzform")
    if not str(eintrag["reason"]).strip():
        raise Offen("Referenz ohne Begruendung")
    r = lauf(["git", "-C", wurzel, "archive", "--format=tar", eintrag["commit"]])
    if r.returncode != 0:
        raise Offen("Commit nicht vorhanden: " + eintrag["commit"])
    baum = os.path.join(d, "ref")
    with tarfile.open(fileobj=io.BytesIO(r.stdout)) as t:
        t.extractall(baum, filter="data")
    quelle = os.path.realpath(os.path.join(baum, eintrag["source"]))
    if not quelle.startswith(os.path.realpath(baum) + os.sep) or not os.path.isfile(quelle):
        raise Offen("Referenzquelle fehlt: " + str(eintrag["source"]))
    exe = os.path.join(d, "ref.bin")
    bericht = os.path.join(d, "ref.json")
    # aus dem Verzeichnis der Quelle: dieselben relativen Pfade wie beim Anlegen
    r = lauf([lyxc, "--std-path=" + std, os.path.basename(quelle), "-o", exe, "--evidence-report", bericht]
             + list(eintrag["options"]), cwd=os.path.dirname(quelle))
    if r.returncode != 0:
        raise Offen("Referenz uebersetzt nicht: " + r.stdout.decode(errors="replace")[-300:])
    with open(bericht, encoding="utf-8") as f:
        b = json.load(f)
    if b["compiler"].get("build_id") != eintrag["compiler_build_id"]:
        raise Offen("anderer Compiler-Build als bei der Referenz")
    if b["subject"]["artifact_sha256"] != eintrag["artifact_sha256"]:
        raise Offen("Artefakthash der Referenz passt nicht")
    with open(quelle, encoding="utf-8") as f:
        return f.read(), os.path.dirname(quelle)


def pruefe(quelle, referenzen, lyxc, std, pflichten, schalter=()):
    """schalter: die Schalter des Release; die Vergleichsprogramme erben sie."""
    ohne_ziel = [x for x in schalter if not x.startswith("--target=")]
    """pflichten: Liste (kennung, art, funktion, referenzname_oder_None)."""
    with open(quelle, encoding="utf-8") as f:
        kandidat = f.read()
    wo = os.path.dirname(os.path.abspath(quelle))
    aus = []
    for kennung, art, fn, ref in pflichten:
        try:
            with tempfile.TemporaryDirectory() as d:
                angabe = {}
                if art == "preserve_behaviour":
                    with open(referenzen, encoding="utf-8") as f:
                        e = json.load(f)["references"].get(ref)
                    if e is None:
                        raise Offen("Referenz unbekannt: %s" % ref)
                    r = lauf(["git", "-C", wo, "rev-parse", "--show-toplevel"])
                    if r.returncode != 0:
                        raise Offen("Quelle liegt nicht in einem Git-Repository")
                    alt_text, alt_wo = referenz(lyxc, std, e, r.stdout.decode().strip(), d)
                    angabe = e.get("domain", {}).get(fn, {})
                    if list(schalter) != list(e["options"]):
                        raise Offen("Release-Schalter %s passen nicht zur Referenz %s" % (list(schalter), e["options"]))
                    if any(x.startswith("--target") and "x86" not in x and x != "--target=linux" for x in schalter):
                        raise Offen("Referenzvergleich nur fuer x86-64")
                    alt = Seite(lyxc, std, alt_text, alt_wo, schalter)
                    neu = Seite(lyxc, std, kandidat, wo, schalter)
                else:
                    profil = art.split(":", 1)[1]
                    if profil == X86:
                        continue      # Bezugsseite, Urteil folgt unten
                    if profil not in ZIELE:
                        raise Offen("Zielprofil ohne Ausfuehrungsweg: " + profil)
                    ziel, qemu = ZIELE[profil]
                    if not shutil.which(qemu):
                        raise Offen(qemu + " fehlt")
                    alt = Seite(lyxc, std, kandidat, wo, ohne_ziel)
                    neu = Seite(lyxc, std, kandidat, wo, ohne_ziel, ziel, qemu)
                aus.append(dict(vergleiche(alt, neu, fn, angabe), id=kennung))
        except (Offen, OSError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired) as x:
            aus.append({"id": kennung, "status": "UNPROVEN", "evidence_kind": None, "open": str(x)})
    # Die x86-Zeile ist die Bezugsseite: belegt ist sie genau dann, wenn es
    # mindestens ein Vergleichsprofil gibt und jedes davon belegt ist.
    nach = {e["id"]: e for e in aus}
    for kennung, art, fn, _ in pflichten:
        if art != "portable:" + X86:
            continue
        andere = [nach.get(k) for k, a, f, _ in pflichten
                  if a.startswith("portable:") and a != art and k.rsplit("/", 1)[0] == kennung.rsplit("/", 1)[0]]
        if andere and all(e and e["status"] == "PASS" for e in andere):
            aus.append({"id": kennung, "status": "PASS", "evidence_kind": "EXHAUSTIVE", "executed": andere[0].get("executed")})
        else:
            aus.append({"id": kennung, "status": "UNPROVEN", "evidence_kind": None,
                        "open": "Bezugsprofil: nicht jedes Vergleichsprofil ist belegt"})
    return aus


def aus_bericht(bericht):
    """Die zu vergleichenden Verpflichtungen eines Belegberichts."""
    aus = []
    for p in bericht["obligations"]:
        if p["kind"] == "preserve_behaviour":
            aus.append((p["id"], p["kind"], p["symbol"], p["domain"].split(": ", 1)[1]))
        elif p["kind"].startswith("portable:") and p["status"] != "UNSUPPORTED":
            aus.append((p["id"], p["kind"], p["symbol"], None))
    return aus


def main():
    a = sys.argv[1:]
    schalter = []
    if "--" in a:
        schalter = a[a.index("--") + 1:]
        a = a[:a.index("--")]
    opt = {"--lyxc": None, "--std-path": None, "--json": None}
    for k in opt:
        if k in a:
            i = a.index(k)
            opt[k] = a[i + 1]
            del a[i:i + 2]
    if len(a) != 2:
        print("ERROR Aufruf: behaviour_compare.py <quelle.lyx> <referenzen.json> [--lyxc p] [--std-path p] [--json aus] [-- Schalter]")
        return 2
    wurzel = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    lyxc = os.path.abspath(opt["--lyxc"] or os.path.join(wurzel, "lyxc"))
    std = os.path.abspath(opt["--std-path"] or wurzel)
    quelle = os.path.abspath(a[0])
    with tempfile.TemporaryDirectory() as d:
        b = os.path.join(d, "r.json")
        r = lauf([lyxc, "--std-path=" + std, quelle, "-o", os.path.join(d, "p"), "--evidence-report", b] + schalter,
                 cwd=os.path.dirname(quelle))
        if r.returncode != 0:
            print("ERROR Bau gescheitert:", r.stdout.decode(errors="replace")[-600:])
            return 2
        with open(b, encoding="utf-8") as f:
            pflichten = aus_bericht(json.load(f))
    if not pflichten:
        print("ERROR keine Verpflichtung mit @preserve_behaviour oder @portable")
        return 2
    erg = pruefe(quelle, os.path.abspath(a[1]), lyxc, std, pflichten, schalter)
    for e in erg:
        print("%s %s %s %s" % (e["status"], e["evidence_kind"], e["id"],
                               e.get("counterexample") or e.get("open") or
                               "Eingaben: %s von %s" % (e.get("executed"), e.get("domain_size"))))
    if opt["--json"]:
        with open(opt["--json"], "w", encoding="utf-8") as f:
            json.dump({"schema": "lyx.behaviour/1.0", "results": erg}, f, indent=1)
    return 1 if any(e["status"] == "FAIL" for e in erg) else 0


if __name__ == "__main__":
    sys.exit(main())
