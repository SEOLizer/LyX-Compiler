#!/usr/bin/env python3
# tools/cap_inventur.py -- #3665: je Capability-Name am ERZEUGNIS messen, was
# seccomp, Landlock, Proxy und das lyxos-CAPS-Feld wirklich durchsetzen.
#
#   python3 -I tools/cap_inventur.py pruefen   # Aufzaehlungen + Messung; Exit 1 bei Luecke
#   python3 -I tools/cap_inventur.py statisch  # nur die Aufzaehlungen
#   python3 -I tools/cap_inventur.py tabelle   # Markdown-Tabelle nach stdout
#
# Umgebung: ROOT (Baum, Vorgabe: Elternverzeichnis), LYXC (Vorgabe ROOT/lyxc).
# Braucht strace (seccomp-Filter und Landlock-Regeln werden beim Start gelesen).
# Test: tests/cap_inventur_test.sh
import itertools, os, re, shutil, subprocess, sys, tempfile

ROOT = os.environ.get("ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LYXC = os.environ.get("LYXC") or os.path.join(ROOT, "lyxc")
BEKANNT = os.path.join(ROOT, "tools", "cap_inventur_bekannt.txt")


def lies(p):
    return open(os.path.join(ROOT, p), encoding="utf-8", errors="replace").read()


def rumpf(text, kopf):
    """Text einer Funktion ab `kopf` bis zur naechsten Funktion."""
    a = text.index(kopf)
    m = re.search(r"\n\s*(pub )?fn ", text[a + len(kopf):])
    return text[a:a + len(kopf) + m.start()] if m else text[a:]


class Registry:
    def __init__(self):
        cap = lies("src/security/capabilities.lyx")
        sc = lies("src/security/seccomp_gen.lyx")
        self.ids = {n: int(v) for n, v in re.findall(r"^pub con (CAP_\w+):\s*int64\s*:=\s*(-?\d+);", cap, re.M)}
        self.count = self.ids.pop("CAP_COUNT")
        self.ids.pop("CAP_UNKNOWN", None)
        self.name = dict(re.findall(r'capId == (CAP_\w+)\s*\)?\s*\{ return "([^"]+)"c;', rumpf(cap, "fn cap_nameOf")))
        self.lookup = {n: c for n, c in re.findall(r'_pathEqN\("([^"]+)"c,\s*path, pathLen\)\s*\{ return (CAP_\w+);', cap)}
        res = rumpf(cap, "pub fn ResolveById")
        self.resolve = {}
        teile = re.split(r"(?:if|else if) capId == (CAP_\w+)\s*\{", res)
        for c, block in zip(teile[1::2], teile[2::2]):
            self.resolve[c] = re.findall(r'out\.s\d := "([^"]+)"c;', block)
        self.implizit = set(re.findall(r"capId == (CAP_\w+)", rumpf(cap, "pub fn IsImplicit")))
        self.mitArgs = set(re.findall(r"capId == (CAP_\w+)", rumpf(cap, "pub fn TakesArgs")))
        self.argNamen = {}
        ia = rumpf(cap, "pub fn IsKnownArg")
        teile = re.split(r"\n    if (capId == CAP_[^{]*)\{", ia)
        for bed, block in zip(teile[1::2], teile[2::2]):
            keys = re.findall(r'_pathEqN\("(\w+)"c', block)
            for c in re.findall(r"CAP_\w+", bed):
                self.argNamen[c] = keys
        # #3818: audit_cap_name (src/tooling/audit.lyx) ist eine eigene Aufzaehlung; was dort
        # fehlt, steht im Sicherheitsbericht als "unknown".
        self.audit = {int(i): n for i, n in re.findall(r'capId == (\d+)\s*\{ return "([^"]+)"c;', rumpf(lies("src/tooling/audit.lyx"), "fn audit_cap_name"))}
        scv = {n: int(v) for n, v in re.findall(r"^con (SC_CAP_\w+):\s*int64\s*:=\s*(\d+);", sc, re.M)}
        self.seccomp = {n: scv.get(c) for n, c in re.findall(r'sc_path_eq\("([^"]+)"c,\s*path, len\)\s*\{ return (SC_CAP_\w+);', sc)}

    def luecken(self):
        """Jede Registry-Zeile braucht eine Zuordnung in jeder Aufzaehlung."""
        f = []
        ids = sorted(self.ids.values())
        if ids != list(range(self.count)):
            f.append(("cap-count", "-", "CAP_* IDs sind nicht lueckenlos 0..CAP_COUNT-1 (%d)" % self.count))
        for c, i in sorted(self.ids.items(), key=lambda x: x[1]):
            n = self.name.get(c)
            if n is None:
                f.append(("ohne-name", c, "cap_nameOf kennt die ID nicht"))
                continue
            if self.lookup.get(n) != c:
                f.append(("ohne-lookup", n, "LookupId bildet den Namen nicht auf %s ab" % c))
            if self.seccomp.get(n) != i:
                f.append(("ohne-seccomp-name", n, "seccomp_cap_id_from_path liefert %s statt %d" % (self.seccomp.get(n), i)))
            if self.audit.get(i) != n:
                f.append(("ohne-auditname", n, "audit_cap_name liefert %s statt %s (Bericht zeigt unknown)" % (self.audit.get(i), n)))
            if c not in self.resolve:
                f.append(("ohne-resolve", n, "ResolveById hat keinen Zweig (Audit zeigt keine Syscalls)"))
        for c in self.mitArgs ^ set(self.argNamen):
            f.append(("args-uneinig", self.name.get(c, c), "TakesArgs und IsKnownArg widersprechen sich"))
        for n in self.lookup:
            if n not in self.name.values():
                f.append(("name-ohne-id", n, "LookupId kennt einen Namen ohne Registry-Zeile"))
        for n in self.seccomp:
            if n not in self.lookup:
                f.append(("seccomp-zusatz", n, "seccomp kennt einen Namen, den LookupId abweist"))
        return f


def syscallNamen():
    for p in ("/usr/include/x86_64-linux-gnu/asm/unistd_64.h", "/usr/include/asm/unistd_64.h"):
        if os.path.exists(p):
            return {int(v): n for n, v in re.findall(r"#define __NR_(\w+) (\d+)", open(p).read())}
    return {}


NR = syscallNamen()


def nrName(n):
    return NR.get(n, "nr%d" % n)


# ---------------------------------------------------------------- BPF ---------
def bpfAusStrace(trace):
    filter_ = []
    for zeile in trace.splitlines():
        if "SECCOMP_MODE_FILTER" not in zeile:
            continue
        prog = []
        for art, inhalt in re.findall(r"BPF_(STMT|JUMP)\(([^)]*)\)", zeile):
            t = [x.strip() for x in inhalt.split(",")]
            prog.append((t[0], t[1], int(t[2], 0) if art == "JUMP" else 0, int(t[3], 0) if art == "JUMP" else 0))
        filter_.append(prog)
    return filter_


def lauf(prog, nr, args):
    a, pc = 0, 0
    while True:
        code, k, jt, jf = prog[pc]
        if "BPF_RET" in code:
            return "ALLOW" in k
        kv = int(k, 0) if re.match(r"^(0x[0-9a-f]+|\d+)$", k) else 0
        if "BPF_LD" in code:
            if kv == 0:
                a = nr
            elif kv == 4:
                a = 0xC000003E
            else:
                idx, halb = divmod(kv - 16, 8)
                a = (args[idx] >> (32 if halb else 0)) & 0xFFFFFFFF
        elif "BPF_ALU" in code:
            assert "BPF_AND" in code, code
            a &= kv
        elif "BPF_JMP" in code and "BPF_JSET" in code:
            pc += jt if a & kv else jf
        elif "BPF_JMP" in code:
            assert "BPF_JEQ" in code, code
            pc += jt if a == kv else jf
        else:
            raise AssertionError("unbekannter BPF-Befehl " + code)
        pc += 1


def erlaubt(prog):
    """Syscall-Nr -> 'frei' | 'bedingt(argN=v,...)'."""
    konst = {0, 1, 2, 3}
    for code, k, _, _ in prog:
        if "BPF_JEQ" in code and re.match(r"^(0x[0-9a-f]+|\d+)$", k):
            konst.add(int(k, 0))
    idxs = sorted({(int(k, 0) - 16) // 8 for code, k, _, _ in prog if "BPF_LD" in code and int(k, 0) >= 16}) if prog else []
    erg = {}
    werte = sorted(konst)
    schraeg = [0x5A5A5A5B] * 6

    def probe(nr, stellen):
        for komb in itertools.product(werte, repeat=len(stellen)):
            args = list(schraeg)
            for i, v in zip(stellen, komb):
                args[i] = v
            if lauf(prog, nr, args):
                yield komb

    # Eine Nummer, die in keinem Vergleich steht, faellt auf KILL durch.
    for nr in sorted(k for k in konst if k < 600):
        if lauf(prog, nr, schraeg):
            erg[nr] = "frei"
            continue
        for breite in (1, 2):
            treffer = []
            for stellen in itertools.combinations(idxs, breite):
                ok = list(probe(nr, stellen))
                if ok:
                    if breite == 1:
                        treffer.append("arg%d=%s" % (stellen[0], "/".join("0x%x" % k[0] for k in ok[:8])))
                    else:
                        treffer.append(" oder ".join("arg%d=0x%x&arg%d=0x%x" % (stellen[0], k[0], stellen[1], k[1]) for k in ok[:4]))
            if treffer:
                erg[nr] = "bedingt(%s)" % ",".join(treffer)
                break
    return erg


# ------------------------------------------------------------- Messung ---------
def capsTlv(pfad):
    d = open(pfad, "rb").read()
    i = 64 + 128
    while i < 64 + 4032 - 3:
        tag, ln = d[i], d[i + 1] | (d[i + 2] << 8)
        if tag == 0:
            break
        if tag == 5:
            return int.from_bytes(d[i + 3:i + 11], "little")
        i += 3 + ln
    return 0


class Messung:
    def __init__(self):
        self.tmp = tempfile.mkdtemp(prefix="capinv")
        self.hatStrace = shutil.which("strace") is not None

    def bau(self, quelle, ziel=None, extra=()):
        q, a = os.path.join(self.tmp, "p.lyx"), os.path.join(self.tmp, "p")
        open(q, "w").write(quelle)
        if os.path.exists(a):
            os.remove(a)
        arg = [LYXC, q, "--std-path=" + ROOT, "-I", self.tmp, "-o", a, *extra]
        if ziel:
            arg.append("--target=" + ziel)
        r = subprocess.run(arg, capture_output=True, text=True, errors="replace", timeout=120)
        return (a if r.returncode == 0 and os.path.exists(a) else None), r.stdout + r.stderr

    def spur(self, binaer, inject=None):
        log = os.path.join(self.tmp, "spur")
        arg = ["strace", "-f", "-v", "-s", "100000", "-o", log, "-e",
               "trace=prctl,seccomp,openat,socketpair,clone,fork,landlock_create_ruleset,landlock_add_rule,landlock_restrict_self"]
        if inject:
            arg += ["-e", "inject=landlock_create_ruleset:error=" + inject]
        r = subprocess.run(arg + [binaer], capture_output=True, timeout=60)
        return open(log, errors="replace").read(), r.returncode

    def miss(self, deklaration):
        """deklaration: Inhalt der eckigen Klammer."""
        q = "@capabilities([%s])\nfn main(): int64 { return 0; }\n" % deklaration
        e = {"linux": False, "lyxos": False}
        a, aus = self.bau(q)
        if a:
            e["linux"] = True
            e["bild"] = open(a, "rb").read()   # #3890: port/path: stehen im Proxy
            spur, _ = self.spur(a)
            progs = bpfAusStrace(spur)
            # Mit Proxy installiert der Kindprozess seinen eigenen Filter; der
            # Filter des Hauptprogramms ist der mit den Argument-Laden bzw. der
            # letzte in der Spur.
            haupt = [z for z in spur.splitlines() if "SECCOMP_MODE_FILTER" in z]
            pidHaupt = spur.split(None, 1)[0] if spur.split() else ""
            for z, p in zip(haupt, progs):
                if z.split(None, 1)[0] == pidHaupt:
                    e["bpf"] = p
            e["proxy"] = "socketpair(" in spur
            e["proxybpf"] = [p for z, p in zip(haupt, progs) if z.split(None, 1)[0] != pidHaupt]
            h = re.findall(r"landlock_create_ruleset\(\{handled_access_fs=([^,}]+)", spur)
            e["handled"] = kurz(h[0]) if h else ""
            e["regeln"], offen = [], None
            for z in spur.splitlines():
                o = re.search(r'openat\(AT_FDCWD, "([^"]*)", [^)]*O_PATH[^)]*\)\s*=\s*(-?\d+)', z)
                if o:
                    offen = o.group(1)
                    if int(o.group(2)) < 0:
                        e["regeln"].append("%s:(fehlt, keine Regel)" % offen)
                r = re.search(r"landlock_add_rule\([^{]*\{allowed_access=([^,}]+)", z)
                if r:
                    e["regeln"].append("%s:%s" % (offen, kurz(r.group(1))))
        else:
            e["fehler"] = aus.strip().splitlines()[-1] if aus.strip() else "?"
        a, aus = self.bau(q, "lyxos")
        if a:
            e["lyxos"] = True
            e["caps"] = capsTlv(a)
            e["lyxosMeldung"] = any("warning" in z.lower() and "apab" in z.lower() for z in aus.splitlines())
        return e


def kurz(masken):
    return "+".join(x.replace("LANDLOCK_ACCESS_FS_", "").strip() for x in masken.split("|"))


ARGWERT = {"path": '"/tmp"', "chip": "1", "host": '"10.0.0.1"', "port": "443", "pin": "4",
           "bus": "1", "cs": "1", "vendor": "1", "product": "2"}


def zeilen(reg):
    m = Messung()
    if not m.hatStrace:
        sys.exit("FEHLER: strace fehlt -- ohne Spur ist nichts gemessen")
    basis = m.miss("system.exit")
    if "bpf" not in basis:
        sys.exit("FEHLER: kein seccomp-Filter in der Spur der Grundlinie: %s" % basis.get("fehler", ""))
    bErl = erlaubt(basis["bpf"])
    out = []
    for c, i in sorted(reg.ids.items(), key=lambda x: x[1]):
        n = reg.name.get(c)
        if n is None:
            continue
        e = m.miss(n)
        z = {"id": i, "name": n, "implizit": c in reg.implizit, "e": e, "const": c}
        if "bpf" in e:
            erl = erlaubt(e["bpf"])
            z["neu"] = {k: v for k, v in erl.items() if bErl.get(k) != v}
            z["weg"] = sorted(set(bErl) - set(erl))
        # Argumente: aendert sich irgendetwas am Erzeugnis?
        z["args"] = []
        for key in reg.argNamen.get(c, []):
            d = m.miss("%s(%s: %s)" % (n, key, ARGWERT[key]))
            if "bpf" not in d:
                z["args"].append((key, "abgewiesen"))
                continue
            wo = []
            if erlaubt(d["bpf"]) != erlaubt(e.get("bpf", d["bpf"])):
                wo.append("seccomp")
            if d.get("regeln") != e.get("regeln") or d.get("handled") != e.get("handled"):
                wo.append("Landlock")
            if d.get("caps") != e.get("caps"):
                wo.append("CAPS")
            if d.get("proxy") and d.get("bild") != e.get("bild"):
                wo.append("Proxy")
            z["args"].append((key, "+".join(wo) if wo else "ohne Wirkung"))
        out.append(z)
    shutil.rmtree(m.tmp)
    return basis, bErl, out


def bekannt():
    s = {}
    if os.path.exists(BEKANNT):
        for z in open(BEKANNT, encoding="utf-8"):
            z = z.split("#", 1)[0].split()
            if len(z) == 2:
                s[(z[0], z[1])] = True
    return s


def messLuecken(reg, rows):
    """Befunde aus der Messung, je (Art, Name, Text)."""
    nach = {v: k for k, v in NR.items()}
    f = []
    for z in rows:
        n, e = z["name"], z["e"]
        if not e["linux"]:
            f.append(("linux-abgewiesen", n, e.get("fehler", "")))
            continue
        if not e["lyxos"]:
            f.append(("lyxos-abgewiesen", n, "uebersetzt nicht fuer lyxos"))
        erl = erlaubt(e["bpf"])
        fehlt = []
        for s in ([] if e["proxy"] else reg.resolve.get(z["const"], [])):
            for wort in re.split(r"/", s.split("(")[0]):
                if wort in nach and nach[wort] not in erl:
                    fehlt.append(wort)
        if fehlt:
            f.append(("registry-syscall-fehlt", n, "laut ResolveById, vom Filter nicht erlaubt: " + ",".join(fehlt)))
    return f


def pruefen():
    reg = Registry()
    f = reg.luecken()
    _, _, rows = zeilen(reg)
    f += messLuecken(reg, rows)
    ok = bekannt()
    gesehen = {(a, n) for a, n, _ in f}
    neu = [x for x in f if (x[0], x[1]) not in ok]
    for a, n, t in neu:
        print("FAIL %s %s: %s" % (a, n, t))
    for a, n in sorted(set(ok) - gesehen):
        # Warnung, nicht rot: wer eine Luecke schliesst, soll nicht daran scheitern.
        print("HINWEIS Eintrag in cap_inventur_bekannt.txt ist erledigt, bitte entfernen: %s %s" % (a, n))
    print("%d Registry-Zeilen gemessen, %d bekannte Luecken, %d neue" % (len(rows), len(f) - len(neu), len(neu)))
    return 1 if neu else 0


def statisch():
    """Nur die Aufzaehlungen im Quelltext (ohne Compiler und strace)."""
    ok = bekannt()
    neu = [x for x in Registry().luecken() if (x[0], x[1]) not in ok]
    for a, n, t in neu:
        print("FAIL %s %s: %s" % (a, n, t))
    print("%d neue Luecken in den Aufzaehlungen" % len(neu))
    return 1 if neu else 0


def tabelle():
    reg = Registry()
    basis, bErl, rows = zeilen(reg)
    stand = subprocess.run([LYXC, "--version"], capture_output=True, text=True).stdout.split("\n")[0]
    commit = subprocess.run(["git", "-C", ROOT, "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip()
    print("Erzeugt von `tools/cap_inventur.py tabelle` -- %s, Quellstand %s, Kernel %s.\n" % (stand, commit, os.uname().release))
    print("Grundlinie `@capabilities([system.exit])`: %d Syscalls erlaubt: %s." % (len(bErl), ", ".join(nrName(k) + ("" if v == "frei" else " [" + v + "]") for k, v in sorted(bErl.items()))))
    print("Landlock der Grundlinie: handled=%s, Regeln=%s; lyxos-CAPS=0x%x.\n" % (basis["handled"] or "-", ",".join(basis["regeln"]) or "-", basis.get("caps", 0)))
    print("| ID | Name | implizit | seccomp: zusaetzlich zur Grundlinie (gemessen) | Landlock-Regel(n) | Proxy | lyxos CAPS | Argumente: Wirkung |")
    print("|---:|---|---|---|---|---|---|---|")
    for z in rows:
        e = z["e"]
        if e["linux"]:
            neu = ", ".join(nrName(k) + ("" if v == "frei" else " [" + v + "]") for k, v in sorted(z["neu"].items())) or "**nichts**"
            ll = "; ".join(e["regeln"]) or "-"
            px = "ja" if e["proxy"] else "-"
        else:
            neu, ll, px = "**uebersetzt nicht**: " + e.get("fehler", ""), "-", "-"
        caps = ("0x%x" % e["caps"] if e["caps"] else ("0 (Warnung)" if e.get("lyxosMeldung") else "0 (still)")) if e["lyxos"] else "uebersetzt nicht"
        args = ", ".join("%s: %s" % a for a in z["args"]) or "-"
        print("| %d | `%s` | %s | %s | %s | %s | %s | %s |" % (z["id"], z["name"], "ja" if z["implizit"] else "-", neu.replace("|", "/"), ll, px, caps, args))
    kinder = {}
    for z in rows:
        for p in z["e"].get("proxybpf", []):
            kinder.setdefault(", ".join(nrName(k) + ("" if v == "frei" else " [" + v + "]") for k, v in sorted(erlaubt(p).items())), []).append(z["name"])
    print("\n### Filter des Proxy-Kindprozesses (%d verschiedene)\n" % len(kinder))
    for k, namen in kinder.items():
        print("* bei %s: %s" % (", ".join("`%s`" % n for n in namen), k))
    print("\n### Abweichungen (Aufzaehlungen und Messung)\n")
    print("| Art | Name | Befund |\n|---|---|---|")
    for a, n, t in reg.luecken() + messLuecken(reg, rows):
        print("| %s | `%s` | %s |" % (a, n, t))


if __name__ == "__main__":
    modus = sys.argv[1] if len(sys.argv) > 1 else ""
    if modus == "pruefen":
        sys.exit(pruefen())
    elif modus == "statisch":
        sys.exit(statisch())
    elif modus == "tabelle":
        tabelle()
    else:
        sys.exit("Aufruf: cap_inventur.py pruefen|statisch|tabelle")
