#!/usr/bin/env python3
"""#3757: kleine Programme, alle Eingaben a = 0..3, gegen das Urteil von lyxc.

Die Eigenschaft: was lyxc mit PASS annimmt, verletzt den Vertrag in KEINEM
Lauf. Beobachtet wird die Wirkung (strace: mmap und socket; Schleifen zaehlen
sich selbst), nicht die Analyse. Gegenprobe auf Leere: es muss angenommene
Programme geben und abgewiesene, die ohne Vertrag wirklich verletzen.

Aufruf: edp_aufzaehlung.py <lyxc> <repo> <arbeitsverzeichnis>
"""
import json
import os
import subprocess
import sys

LYXC, ROOT, TMP = sys.argv[1:4]
EINGABEN = 4
KOPF = """import std.alloc;
var cnt: int64;
fn h_alloc(a: int64): int64 { var p: int64 := alloc(8); return a; }
fn h_net(a: int64): int64 { return sys_socket(2, 1, 0); }
fn h_pure(a: int64): int64 { return a + 1; }
"""
BLATT = {
    "rein": "s := a;",
    "rein_helfer": "s := h_pure(a);",
    "alloc": "var p: int64 := alloc(8); s := 1;",
    "alloc_helfer": "s := h_alloc(a);",
    "intstr": "var t: pchar := IntToStr(a); s := 1;",
    "socket": "s := sys_socket(2, 1, 0);",
    "socket_helfer": "s := h_net(a);",
}


def bau(name, attr, rumpf, bericht=True):
    quelle = os.path.join(TMP, name + ".lyx")
    with open(quelle, "w") as f:
        f.write(KOPF + "%s\nfn f(a: int64): int64 { var s: int64 := 0; %s }\n"
                "fn main(argc: int64, argv: pchar): int64 { return f(argc - 1); }\n" % (attr, rumpf))
    aus, rep = os.path.join(TMP, name), os.path.join(TMP, name + ".json")
    for p in (aus, rep):
        if os.path.exists(p):
            os.unlink(p)
    cmd = [LYXC, "--std-path=" + ROOT, quelle, "-o", aus]
    if bericht:
        cmd += ["--evidence-report", rep]
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    return r.returncode == 0 and os.path.exists(aus), aus, rep


def lauf(aus, a):
    spur = os.path.join(TMP, "spur")
    r = subprocess.run(["strace", "-f", "-e", "trace=mmap,socket", "-o", spur, aus] + ["x"] * a,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
    with open(spur) as f:
        t = f.read()
    return r.returncode, t.count("mmap("), t.count("socket(")


def status(rep, art):
    with open(rep) as f:
        o = [p for p in json.load(f)["obligations"] if p["kind"] == art]
    return o[0]["status"] if o else None


fehler = []
ok, aus, _ = bau("basis", "", "s := a; return s;", False)
assert ok, "Nullprogramm baut nicht"
basis = lauf(aus, 0)[1]

formen = []
for n1, b1 in BLATT.items():
    for n2 in ("rein", "alloc", "socket"):
        for k in (1, 9):   # 9: der erste Zweig laeuft nie
            formen.append(("%s_%s_%d" % (n1, n2, k),
                           "if (a == %d) { %s } else { %s } return s;" % (k, b1, BLATT[n2])))
    formen.append((n1 + "_schleife",
                   "var i: int64 := 0; while (i < a) { %s i := i + 1; } return s;" % b1))

for attr, art, spalte in (("@no_heap", "no_heap", 1), ("@no_network", "no_network", 2)):
    angenommen = verletzt = 0
    for name, rumpf in formen:
        ok, aus, rep = bau("p", attr, rumpf)
        if ok and status(rep, art) == "PASS":
            angenommen += 1
            for a in range(EINGABEN):
                werte = lauf(aus, a)
                if (spalte == 1 and werte[1] > basis) or (spalte == 2 and werte[2] > 0):
                    fehler.append("UNBERECHTIGTES PASS %s %s a=%d: mmap=%d socket=%d" % (art, name, a, werte[1], werte[2]))
        else:
            ok2, aus2, _ = bau("q", "", rumpf, False)
            assert ok2, "ohne Vertrag baut nicht: " + name
            for a in range(EINGABEN):
                werte = lauf(aus2, a)
                if (spalte == 1 and werte[1] > basis) or (spalte == 2 and werte[2] > 0):
                    verletzt += 1
                    break
    print("%s: %d Programme, %d PASS, %d abgewiesen mit beobachteter Verletzung" % (art, len(formen), angenommen, verletzt))
    if angenommen < 5 or verletzt < 5:
        fehler.append("Aufzaehlung leer fuer " + art)

# @wcet: Iterationen zaehlen sich selbst, der Rueckgabewert ist die Zahl.
angenommen = abgewiesen = 0
for aussen in (0, 1, 3, 5):
    for innen in (0, 2, 4):
        for n in (1, 4, 6, 12, 20, 24):
            rumpf = ("cnt := 0; var i: int64 := 0; while (i < %d) { cnt := cnt + 1; var j: int64 := 0; "
                     "while (j < %d) { cnt := cnt + 1; j := j + 1; } i := i + 1; } return cnt;" % (aussen, innen))
            ok, aus, rep = bau("w", "@wcet(%d)" % n, rumpf)
            if ok and status(rep, "wcet") == "PASS":
                angenommen += 1
                for a in range(EINGABEN):
                    zahl = lauf(aus, a)[0]
                    if zahl > n:
                        fehler.append("UNBERECHTIGTES PASS wcet(%d) bei %d Iterationen (%d x %d)" % (n, zahl, aussen, innen))
            else:
                abgewiesen += 1
print("wcet: %d PASS, %d abgewiesen" % (angenommen, abgewiesen))
if angenommen < 5 or abgewiesen < 5:
    fehler.append("Aufzaehlung leer fuer wcet")

for z in fehler[:10]:
    print("FAIL " + z)
sys.exit(1 if fehler else 0)
