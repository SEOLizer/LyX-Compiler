#!/usr/bin/env python3
# tools/edp_inventur.py -- #3751: Attributbindung und vorhandene Berichtsschalter
# am lyxc selbst messen.  edp_inventur.py attribute | wirkung | schalter
import json, os, re, shutil, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cap_inventur import ROOT, LYXC

D = tempfile.mkdtemp(prefix="edp")


def lyxc(quelle, *extra):
    q, a = os.path.join(D, "p.lyx"), os.path.join(D, "p")
    open(q, "w").write(quelle + "\n")
    r = subprocess.run([LYXC, q, "--std-path=" + ROOT, "-o", a, *extra], capture_output=True, text=True, errors="replace", timeout=120, cwd=D)
    return r.returncode, r.stdout + r.stderr


def urteil(quelle, name):
    rc, aus = lyxc(quelle)
    z = [l for l in aus.splitlines() if re.match(r"(error|codegen|sema error|Parse error)|.*: (sema )?error", l)]
    if rc != 0:
        if "unbekanntes Attribut" in aus:
            return "unbekannt"
        return "Fehler: " + re.sub(r" \[Spalte \d+\]", "", z[0] if z else "rc %d" % rc)[:70].replace("|", "/")
    return "angenommen, Warnung" if re.search(r"(?i)warn[^\n]*@?%s\b" % name, aus) else "angenommen"


ATTR = {"export": "", "packed": "", "redundant": "", "volatile": "", "align": "(8)", "energy": "(3)", "cpu": "(avx2)", "fastpath": "",
        "big_endian": "", "capabilities": "([system.exit])", "jni": "(\"x\")", "lifecycle": "(\"x\")", "critical": "", "flight_crit": "",
        "wcet": "(5)", "stack_limit": "(4096)", "dal": "(\"C\")", "integrity": "(mode: software_lockstep)", "description": "(\"x\")",
        "operation": "(id: \"a.b\", version: \"1.0.0\", risk: low)", "io_check": "(on)", "overflow_check": "(on)", "bounds_check": "(on)",
        "allow": "(W001)", "preserve_behaviour": "(\"v1\")", "no_heap": "", "tippfehler": ""}
M = "\nfn main(): int64 { return 0; }"
ORTE = [
    ("fn", "%A\nfn f(): void { }" + M),
    ("Methode", "type K = class { %A\nfn m(): void { } };" + M),
    ("struct", "%A\ntype S = struct { a: int64; };" + M),
    ("Alias", "%A\ntype A = int64;" + M),
    ("Feld", "type S = struct { %A\na: int64; };" + M),
    ("global var", "%A\nvar g: int64 := 1;" + M),
    ("lokal var", "fn main(): int64 { %A\nvar x: int64 := 0; return x; }"),
    ("Anweisung", "fn main(): int64 { var x: int64 := 0;\n%A\nx := 1; return x * 0; }"),
]


def attribute():
    print("| Attribut | " + " | ".join(o for o, _ in ORTE) + " |\n|---|" + "---|" * len(ORTE))
    codes, zellen = {}, []
    for n, arg in ATTR.items():
        z = []
        for _, v in ORTE:
            u = urteil(v.replace("%A", "@" + n + arg), n)
            if u.startswith("angenommen"):
                k = "ja" if u == "angenommen" else "ja, W"
            elif u == "unbekannt":
                k = "unbekannt"
            else:
                k = "F%d" % codes.setdefault(u, len(codes) + 1)
            z.append(k)
        print("| `@%s%s` | %s |" % (n, arg, " | ".join(z)))
    print("\nFehlerschluessel:\n")
    for t, i in codes.items():
        print("- F%d: `%s`" % (i, t[8:].strip()))


GROSS = "var a: int64[32]; a[x] := 1;"
W = [
    ("@stack_limit(64) an fn", "@stack_limit(64) fn f(x: int64): void { %s }" % GROSS + M),
    ("@stack_limit(64) an Methode", "type K = class { @stack_limit(64)\nfn f(x: int64): void { %s } };" % GROSS + M),
    ("@stack_limit(64) als Anweisung", "fn f(x: int64): void { @stack_limit(64)\n%s }" % GROSS + M),
    ("@stack_limit(64) vor struct", "@stack_limit(64)\ntype S = struct { a: int64; };\nfn f(x: int64): void { %s }" % GROSS + M),
    ("@wcet(1) an fn", "@wcet(1) fn f(x: int64): void { for i := 0 to 9 do { } }" + M),
    ("@wcet(1) an Methode", "type K = class { @wcet(1)\nfn f(x: int64): void { for i := 0 to 9 do { } } };" + M),
    ("@wcet(1) vor globaler Variable", "@wcet(1)\nvar g: int64 := 0;\nfn f(x: int64): void { for i := 0 to 9 do { } }" + M),
    ("@wcet(1) vor Alias", "@wcet(1)\ntype A = int64;\nfn f(x: int64): void { for i := 0 to 9 do { } }" + M),
]


def wirkung():
    print("| Sonde (Rumpf verletzt die Schranke) | Ergebnis |\n|---|---|")
    for t, q in W:
        u = urteil(q, "x")
        print("| %s | %s |" % (t, "abgewiesen (Zusage greift oder Ort ist gesperrt): " + u[8:] if u.startswith("Fehler") else "**uebersetzt**, keine Pruefung"))


def schalter():
    q = "@wcet(5) fn f(x: int64): int64 { if (x > 0 && x < 9) { return 1; } return 0; }\nfn main(): int64 { return f(1) * 0; }"
    print("| Schalter | Exit | Erzeugte Dateien neben dem Binary | erste Ausgabezeile nach dem Banner |\n|---|---:|---|---|")
    for s in (["--map-file"], ["--compile-profile"], ["--compile-profile=prof.json"], ["--mcdc"], ["--mcdc-report"],
              ["--mcdc", "--mcdc-report"], ["--static-analysis"], ["--provenance"], ["--dump-sema"], ["--dump-ir"], ["--lint"],
              ["--perf-report"], ["--evidence-report"], ["--capability-report=c.json"], ["--flow=report"]):
        for f in os.listdir(D):
            os.remove(os.path.join(D, f))
        rc, aus = lyxc(q, *s)
        neu = sorted(f for f in os.listdir(D) if f not in ("p", "p.lyx"))
        for f in neu:
            if f.endswith(".json"):
                try:
                    j = json.load(open(os.path.join(D, f)))
                    neu[neu.index(f)] = "%s (JSON, Schluessel: %s)" % (f, ", ".join(list(j)[:4]))
                except ValueError:
                    pass
        z = [l for l in aus.splitlines() if l.strip() and not re.match(r"lyxc |Copyright|Lyx Compiler", l)]
        print("| `%s` | %d | %s | %s |" % (" ".join(s), rc, ", ".join(neu) or "-", (z[0] if z else "-").replace(D + "/", "").replace("|", "/")[:100]))

    rc, aus = lyxc(q)
    r = subprocess.run([LYXC, "--check-binary", os.path.join(D, "p")], capture_output=True, text=True, cwd=D)
    z = [l for l in (r.stdout + r.stderr).splitlines() if l.strip() and not re.match(r"lyxc ", l)]
    print("| `--check-binary <Binary>` | %d | - | %s |" % (r.returncode, " / ".join(z[:3]).replace(D + "/", "")))


if __name__ == "__main__":
    f = {"attribute": attribute, "wirkung": wirkung, "schalter": schalter}.get(sys.argv[1] if len(sys.argv) > 1 else "")
    if not f:
        sys.exit("Aufruf: edp_inventur.py attribute|wirkung|schalter")
    f()
    shutil.rmtree(D)
