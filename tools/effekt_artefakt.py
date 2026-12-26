#!/usr/bin/env python3
# tools/effekt_artefakt.py -- #3675: das Erzeugnis gegen die erreichbare Menge.
#
#   effekt_artefakt.py pruefen BINAER MAP BERICHT
#       BERICHT: Ausgabe von `lyxc --gc-functions-bericht --map-file`. Keine
#       weggelassene Funktion steht in der Karte, und jeder direkte Aufruf im
#       Code trifft den Anfang eines Symbols. Exit 1 sonst.
#   effekt_artefakt.py schreibfolge BINAER MAP
#       nennt jede Funktion mit den Syscalls open + write + close (die Folge von
#       WriteFile) und jedes Vorkommen der Konstante O_WRONLY|O_CREAT|O_TRUNC.
#       Am Code, nicht am Namen: Inlining verlegt Rumpfe.
#   effekt_artefakt.py fuzz [ANZAHL]   Zufallsprogramme mit bekanntem Aufrufgraph
#
# Umgebung: ROOT, LYXC.
import collections, concurrent.futures, os, random, re, shutil, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import effekt_scan
from cap_inventur import ROOT, LYXC

# Der Helferblock und der Proxy tragen keine Symbole; die Karte schlaegt sie
# diesem Namen zu (docs/cdc-effektquellen.md).
OHNE_SYMBOL = "__lyx_f64_to_str_chk"


def karte(mapdatei):
    """Wie effekt_scan.karte, ohne die Platzhalter: cg_collectImportLabels traegt
    jeden Import erst mit Zeile 0 an der Sammelstelle ein. Die Stelle gehoert der
    Funktion, die dort wirklich beginnt."""
    z = [m.groups() for m in (re.match(r"\s+0x([0-9a-f]+)\s+0x[0-9a-f]+\s+(\d+)\s+(\S+)", x)
                              for x in open(mapdatei, errors="replace")) if m]
    echt = {n for _, zeile, n in z if zeile != "0"}
    return sorted((int(a, 16), n) for a, zeile, n in z if zeile != "0" or n not in echt)


effekt_scan.karte = karte


def befehle(binaer, mapdatei):
    """(Funktion, Adresse, Befehl) der ganzen .text, je Symbol neu angesetzt."""
    t = open(mapdatei, errors="replace").read()
    m = re.search(r"\.text\s+0x([0-9a-f]+)\s+(\d+)", t)
    anfang, laenge = int(m.group(1), 16), int(m.group(2))
    basis = anfang & ~0xFFF
    daten = open(binaer, "rb").read()[anfang - basis:anfang - basis + laenge]
    sym = effekt_scan.karte(mapdatei)
    grenzen = sorted({anfang, anfang + laenge, *(a for a, _ in sym if anfang <= a < anfang + laenge)})
    namen = dict(sym)
    aus = []
    with tempfile.NamedTemporaryFile() as f:
        for a, b in zip(grenzen, grenzen[1:]):
            f.seek(0)
            f.truncate()
            f.write(daten[a - anfang:b - anfang])
            f.flush()
            r = subprocess.run(["objdump", "-D", "-z", "--no-show-raw-insn", "-b", "binary", "-mi386:x86-64",
                                "-Mintel", "--adjust-vma=0x%x" % a, f.name], capture_output=True, text=True, check=True)
            for z in r.stdout.splitlines():
                t2 = re.match(r"\s*([0-9a-f]+):\s+(.*)", z)
                if t2:
                    aus.append((namen.get(a, "<startblock>"), int(t2.group(1), 16), t2.group(2)))
    return aus, sym, anfang, anfang + laenge


def kurz(name):
    return name.split("_", 1)[1] if "_" in name and not name.startswith("_") else name


def pruefen(binaer, mapdatei, bericht):
    text = open(bericht, errors="replace").read()
    weg = set(re.findall(r"gc: weggelassen (\S+)", text))
    sym = effekt_scan.karte(mapdatei)
    namen = {n for _, n in sym}
    befund = []
    for w in sorted(weg):
        # private Funktion einer Unit steht als <unit>_<name> in der Karte
        treffer = [n for n in namen if n == w or n.endswith("_" + w) and not n.startswith("__")]
        if treffer:
            befund.append("weggelassen, aber in der Karte: %s (%s)" % (w, ", ".join(treffer)))
    code, sym, a, b = befehle(binaer, mapdatei)
    starts = {x for x, _ in sym}
    aufrufe = 0
    for f, adr, u in code:
        t = re.match(r"call\s+0x([0-9a-f]+)$", u)
        if not t or f == OHNE_SYMBOL:
            continue
        ziel = int(t.group(1), 16)
        if not a <= ziel < b:
            continue
        aufrufe += 1
        # in den symbollosen Block hinein ist erlaubt
        davor = [n for x, n in sym if x <= ziel]
        # Der Startblock traegt vor dem ersten Symbol eigene Helfer.
        if ziel not in starts and not (davor and davor[-1] == OHNE_SYMBOL) and not (not davor and f == "<startblock>"):
            befund.append("unerwartetes Aufrufziel 0x%x aus %s" % (ziel, f))
    for x in befund:
        print(x)
    print("%d weggelassen, %d direkte Aufrufe, %d Befunde" % (len(weg), aufrufe, len(befund)))
    return 1 if befund or not aufrufe else 0


def schreibfolge(binaer, mapdatei):
    je = collections.defaultdict(set)
    for f, _, n in effekt_scan.stellen(binaer, mapdatei):
        je[f].add(n)
    for f, s in sorted(je.items()):
        if {1, 2, 3} <= s:
            print("Schreibfolge open+write+close in " + f)
    for f, _, u in befehle(binaer, mapdatei)[0]:
        if re.search(r",\s*0x241$", u):
            print("O_WRONLY|O_CREAT|O_TRUNC in " + f)


# ── Fuzzing ──────────────────────────────────────────────────────────────
EFFEKTE = [("fs.create", 'mkdir("/nirgends/x"c, 0)'), ("fs.delete", 'sys_unlink("/nirgends/x"c)'),
           ("fs.perm", 'chmod("/nirgends/x"c, 0)'), ("system.rand", "sys_getrandom(0, 0, 0)"),
           ("ipc.shm", "sys_shmget(1, 0, 0)"), ("ipc.sem", "sys_semget(1, 0, 0)"),
           ("ipc.queue", "sys_msgget(1, 0)"), ("fs.meta", 'sys_access("/nirgends"c, 0)')]


def programm(seed, verz):
    """Schreibt m.lyx + Units; liefert (erwartetes E, offen?)."""
    z = random.Random(seed)
    n = z.randint(6, 30)
    units = ["u%d" % i for i in range(z.randint(1, 3))]
    wo = [z.choice(units) for _ in range(n)]
    eff = [z.choice(EFFEKTE) if z.random() < 0.5 else None for _ in range(n)]
    # Aufrufe nur auf oeffentliche oder Unit-eigene; Units bilden keinen Zyklus
    ruft = [[] for _ in range(n)]
    for i in range(n):
        for j in z.sample(range(n), z.randint(0, 2)):
            if units.index(wo[j]) <= units.index(wo[i]):
                ruft[i].append(j)
    kette = z.random() < 0.3
    if kette:  # lange Kette, Gerufene vor dem Rufer
        for i in range(1, n):
            if units.index(wo[i - 1]) <= units.index(wo[i]):
                ruft[i].append(i - 1)
    pub = [True if any(wo[i] != wo[j] for i in range(n) if j in ruft[i]) else z.random() < 0.4 for j in range(n)]
    wurzeln = z.sample(range(n), z.randint(1, 3))
    for j in wurzeln:
        pub[j] = True
    ini = z.randrange(n) if z.random() < 0.4 else None
    zeiger = z.randrange(n) if z.random() < 0.25 else None
    for j in (ini, zeiger):
        if j is not None:
            pub[j] = True
    text = {u: ["unit %s;" % u] + ["import %s;" % v for v in units[:units.index(u)]] for u in units}
    # gleichnamige private Blaetter in jeder Unit, gleicher Effekt
    doppelt = z.choice(EFFEKTE)
    benutzt_doppelt = set()
    for u in units:
        text[u].append("fn blatt(): int64 { var i: int64 := 0; while (i < 1) { i := i + 1; } %s; return 1; }" % doppelt[1])
    for i in range(n):
        r = ["var s: int64 := d;"]
        if z.random() < 0.1:
            r += ["s := s + 0;"] * 300
        if eff[i]:
            r.append("%s;" % eff[i][1])
        for j in ruft[i]:
            r.append("if (d > 0) { s := s + f%d(d - 1); }" % j)
        if z.random() < 0.2:
            r.append("if (d > 0) { s := s + blatt(); }")
            benutzt_doppelt.add(i)
        text[wo[i]].append("%sfn f%d(d: int64): int64 { %s return s & 63; }" % ("pub " if pub[i] else "", i, " ".join(r)))
    for u in units:
        open(os.path.join(verz, u + ".lyx"), "w").write("\n".join(text[u]) + "\n")
    m = ["import %s;" % u for u in units]
    if ini is not None:
        m.append("var g: int64 := f%d(1);" % ini)
    r = ["var s: int64 := 0;"] + ["s := s + f%d(3);" % j for j in wurzeln]
    if zeiger is not None:
        r.append("var p: fn(int64): int64 := f%d; s := s + p(1);" % zeiger)
    if ini is not None:
        r.append("s := s + g;")
    m.append("fn main(): int64 { %s return s & 63; }" % " ".join(r))
    open(os.path.join(verz, "m.lyx"), "w").write("\n".join(m) + "\n")
    da, offen_ = set(), [*wurzeln, *(x for x in (ini, zeiger) if x is not None)]
    while offen_:
        i = offen_.pop()
        if i not in da:
            da.add(i)
            offen_ += ruft[i]
    soll = {eff[i][0] for i in da if eff[i]}
    if da & benutzt_doppelt:
        soll.add(doppelt[0])
    return soll, zeiger is not None


def einFall(seed):
    d = tempfile.mkdtemp(prefix="effuzz")
    weg = 0
    try:
        soll, offen_ = programm(seed, d)

        def bau(*extra):
            r = subprocess.run([LYXC, "m.lyx", "-I", ".", "--std-path=" + ROOT, *extra], cwd=d,
                               capture_output=True, text=True, errors="replace", timeout=300)
            if r.returncode:
                raise RuntimeError("Bau %s: %s" % (extra, r.stdout[-600:]))
            return r.stdout + r.stderr

        def rc(n):
            return subprocess.run([os.path.join(d, n)], cwd=d, capture_output=True, timeout=20).returncode

        bau("-o", "voll")
        out = bau("--gc-functions-bericht", "--effects", "--map-file", "-o", "gc")
        open(os.path.join(d, "bericht"), "w").write(out)
        weg = out.count("gc: weggelassen ")
        if rc("voll") != rc("gc"):
            return "seed %d: rc %d/%d" % (seed, rc("voll"), rc("gc")), weg
        e = re.search(r"Effektmenge: \{(.*)\}", out).group(1)
        ist = {x for x in e.split(", ") if x} - {"unbekannt", "konsole", "system.exit"}
        if ist != soll:
            return "seed %d: E %s, erwartet %s" % (seed, sorted(ist), sorted(soll)), weg
        if ("Effektergebnis: UNPROVEN" in out) != offen_:
            return "seed %d: offen erwartet %s" % (seed, offen_), weg
        import contextlib, io
        puffer = io.StringIO()
        with contextlib.redirect_stdout(puffer):
            befund = pruefen(os.path.join(d, "gc"), os.path.join(d, "gc.map"), os.path.join(d, "bericht"))
        if befund:
            return "seed %d: %s" % (seed, puffer.getvalue()), weg
        return None, weg
    except Exception as x:
        return "seed %d: %s" % (seed, x), weg
    finally:
        shutil.rmtree(d)


def fuzz(anzahl):
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        erg = list(pool.map(einFall, range(1, anzahl + 1)))
    fehler = [x for x, _ in erg if x]
    weg = sum(n for _, n in erg)
    for x in fehler[:10]:
        print(x)
    print("%d Programme, %d Funktionen weggelassen, %d Fehler" % (anzahl, weg, len(fehler)))
    return 1 if fehler or not weg else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["pruefen"] and len(a) == 4:
        sys.exit(pruefen(*a[1:]))
    if a[:1] == ["schreibfolge"] and len(a) == 3:
        schreibfolge(a[1], a[2])
        sys.exit(0)
    if a[:1] == ["fuzz"]:
        sys.exit(fuzz(int(a[1]) if len(a) > 1 else 40))
    sys.exit("Aufruf: effekt_artefakt.py pruefen BINAER MAP BERICHT | schreibfolge BINAER MAP | fuzz [ANZAHL]")
