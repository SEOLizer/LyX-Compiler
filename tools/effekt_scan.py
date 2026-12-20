#!/usr/bin/env python3
# tools/effekt_scan.py -- #3666: Syscall-Stellen eines x86-64-Erzeugnisses
# (Linux) und ihre Herkunft. Gemessen wird die Befehlsfolge (objdump), nicht die
# Bytefolge 0F 05, damit Konstanten nicht als Aufruf zaehlen.
#
#   effekt_scan.py stellen BINAER MAP     Funktion <TAB> Adresse <TAB> Nummer|dynamisch|unbestimmt
#   effekt_scan.py liste                  docs-Tabelle Builtin -> Syscalls (Markdown)
#   effekt_scan.py laufzeit               docs-Tabelle Startcode/Runtime je Szenario
#   effekt_scan.py stdfs                  docs-Tabelle std.fs: Funktion -> Syscalls, Rechte
#   effekt_scan.py pruefen LISTE QUELLE   jede Stelle von QUELLE ist einer Zeile von LISTE
#                                         (Markdown) zugeordnet; Exit 1 sonst
# Umgebung: ROOT, LYXC. Test: tests/effekt_inventur_test.sh
import collections, concurrent.futures, os, re, shutil, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cap_inventur  # dieselbe Nummerntabelle und Filtermessung
from cap_inventur import ROOT, LYXC, lies, nrName

SCHREIBT_RAX = re.compile(r"^(mov|movabs|xor|pop|lea|movzx|movsx|movsxd|add|sub|or|and)\s+(rax|eax|al)\b(?:,\s*(.*))?$")


def karte(mapdatei):
    sym = []
    for z in open(mapdatei, errors="replace"):
        m = re.match(r"\s+0x([0-9a-f]+)\s+0x[0-9a-f]+\s+\d+\s+(\S+)", z)
        if m:
            sym.append((int(m.group(1), 16), m.group(2)))
    return sorted(sym)


def stellen(binaer, mapdatei):
    m = re.search(r"\.text\s+0x([0-9a-f]+)\s+(\d+)", open(mapdatei, errors="replace").read())
    anfang, laenge = int(m.group(1), 16), int(m.group(2))
    basis = anfang & ~0xFFF  # erstes PT_LOAD beginnt bei Dateiversatz 0
    daten = open(binaer, "rb").read()[anfang - basis:anfang - basis + laenge]
    sym = karte(mapdatei)
    grenzen = sorted({anfang, anfang + laenge, *(a for a, _ in sym if anfang <= a < anfang + laenge)})
    # Je Funktion eigens dekodieren: ein linearer Lauf ueber .text geraet an
    # eingestreuten Daten aus dem Takt und verliert die Befehlsgrenzen.
    treffer = [anfang + m.start() for m in re.finditer(rb"(?=\x0f\x05)", daten)]
    aus = []
    for von, bis in zip(grenzen, grenzen[1:]):
        if not any(von <= t < bis for t in treffer):
            continue
        dis = subprocess.run(["objdump", "-D", "-b", "binary", "-mi386:x86-64", "-Mintel", "-z", "--no-show-raw-insn",
                              "--adjust-vma=0x%x" % basis, "--start-address=0x%x" % von,
                              "--stop-address=0x%x" % bis, binaer],
                             capture_output=True, text=True, check=True).stdout
        befehle = [(int(a, 16), t.strip()) for a, t in re.findall(r"^\s*([0-9a-f]+):\t(.*)$", dis, re.M)]
        fn = next((n for a, n in reversed(sym) if a <= von), "<startblock>")
        for i, (adr, t) in enumerate(befehle):
            if t == "syscall":
                aus.append((fn, adr, nummer(befehle, i)))
    return aus


def nummer(befehle, i):
    for j in range(i - 1, max(i - 40, -1), -1):
        u = befehle[j][1]
        if u == "syscall" or u.startswith("call") or u.startswith("ret"):
            break
        r = SCHREIBT_RAX.match(u)
        if r:
            op, _, quelle = r.groups()
            if op in ("mov", "movabs") and quelle and re.match(r"^0x[0-9a-f]+$", quelle):
                return int(quelle, 16)
            if op == "xor" and quelle in ("eax", "rax"):
                return 0
            return "dynamisch"
    return "unbestimmt"


def bau(tmp, quelle, extra=()):
    q, a = os.path.join(tmp, "p.lyx"), os.path.join(tmp, "p")
    open(q, "w").write(quelle)
    r = subprocess.run([LYXC, q, "--std-path=" + ROOT, "--map-file", "-o", a, *extra],
                       capture_output=True, text=True, errors="replace", timeout=120)
    return (a, a + ".map") if r.returncode == 0 and os.path.exists(a) else None


def zaehle(erz):
    return collections.Counter(nr for _, _, nr in stellen(*erz))


def builtins():
    return sorted(set(re.findall(r'_regBuiltin(?:Heap|Con)?\("(\w+)"\)', lies("src/sema.lyx"))))


def probeBuiltin(name, basis, tmp):
    """Gegenueber der Grundlinie neue Syscall-Nummern, None = keine Probe uebersetzt."""
    d = tempfile.mkdtemp(dir=tmp)
    erg = None
    for k in range(7):
        for args in (["0"] * k, ['"x"c'] + ["0"] * (k - 1), ['"x"c'] * k, ["0", '"x"c'] + ["0"] * (k - 2)):
            if len(args) != k:
                continue
            erz = bau(d, "fn main(): int64 {\n  %s(%s);\n  return 0;\n}\n" % (name, ", ".join(args)))
            if erz:
                erg = (erg or collections.Counter()) | (zaehle(erz) - basis)
                break
    return erg


def messe():
    tmp = tempfile.mkdtemp(prefix="effekt")
    basis = zaehle(bau(tmp, "fn main(): int64 { return 0; }\n"))
    namen = builtins()
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 4) as pool:
        erg = dict(zip(namen, pool.map(lambda n: probeBuiltin(n, basis, tmp), namen)))
    shutil.rmtree(tmp)
    return basis, erg


def zelle(c):
    return ", ".join("%s (%d)" % (nrName(n), n) if isinstance(n, int) else n for n in sorted(c, key=str))


def liste():
    basis, erg = messe()
    print("### Grundlinie: Syscalls eines leeren `main`\n")
    print("| Nummer | Syscall | Stellen |\n|---:|---|---:|")
    for n, k in sorted(basis.items(), key=lambda x: str(x[0])):
        print("| %s | %s | %d |" % (n, nrName(n) if isinstance(n, int) else "-", k))
    print("\n### Builtins mit eigenen Syscall-Stellen (gemessen je Name)\n")
    print("| Builtin | Syscalls (Nummer) |\n|---|---|")
    for n, c in sorted(erg.items()):
        if c:
            print("| `%s` | %s |" % (n, zelle(c)))
    ohne = [n for n, c in sorted(erg.items()) if c is not None and not c]
    nicht = [n for n, c in sorted(erg.items()) if c is None]
    print("\n### Ohne zusaetzliche Syscall-Stelle (%d)\n\n%s" % (len(ohne), " ".join("`%s`" % n for n in ohne)))
    print("\n### Nicht gemessen: Probe uebersetzt fuer Linux x86-64 nicht (%d)\n\n%s" % (len(nicht), " ".join("`%s`" % n for n in nicht)))


def rechteJeSyscall():
    """Syscall-Nr -> Capabilities, deren Filter sie zusaetzlich freigibt (cap_inventur)."""
    basis, bErl, rows = cap_inventur.zeilen(cap_inventur.Registry())
    je = collections.defaultdict(list)
    for z in rows:
        for nr in z.get("neu", {}):
            je[nr].append(z["name"])
    for nr, namen in je.items():
        fs = [n for n in namen if n.startswith("fs.")]
        if fs:
            je[nr] = fs
    # Kombinationsregel: erst beide Rechte geben rename frei (gemessen).
    m = cap_inventur.Messung()
    e = m.miss("fs.create, fs.delete")
    einzeln = set().union(*(z.get("neu", {}) for z in rows if z["name"] in ("fs.create", "fs.delete")))
    for nr in set(cap_inventur.erlaubt(e["bpf"])) - set(bErl) - einzeln:
        je[nr] = ["fs.create` und `fs.delete"]
    shutil.rmtree(m.tmp)
    return bErl, je


def stdfs():
    """Je oeffentlicher Funktion von std.fs: erreichbare Syscalls und noetige Rechte."""
    tmp = tempfile.mkdtemp(prefix="effekt")
    kopf = "import std.fs;\n"
    basis = zaehle(bau(tmp, kopf + "fn main(): int64 { return 0; }\n", ("--gc-functions",)))
    bErl, je = rechteJeSyscall()
    print("| Funktion | Syscalls (Nummer) | Recht laut Filter (Grundlinie = ohne) |\n|---|---|---|")
    for name, params in re.findall(r"^pub fn (\w+)\(([^)]*)\)", lies("std/fs.lyx"), re.M):
        args = ['"x"c' if t.strip() == "pchar" else "false" if t.strip() == "bool" else "0"
                for t in (x.split(":", 1)[1] for x in params.split(",") if ":" in x)]
        erz = bau(tmp, kopf + "fn main(): int64 {\n  %s(%s);\n  return 0;\n}\n" % (name, ", ".join(args)), ("--gc-functions",))
        if not erz:
            print("| `%s` | NICHT GEMESSEN: Probe uebersetzt nicht | |" % name)
            continue
        neu = zaehle(erz) - basis
        rechte = []
        for n in sorted(neu, key=str):
            if n not in bErl:
                rechte.append("%s: %s" % (nrName(n), " oder ".join("`%s`" % c for c in je.get(n, [])) or "**keines gibt ihn frei**"))
        print("| `%s` | %s | %s |" % (name, zelle(neu) or "-", "; ".join(rechte) or "-"))
    shutil.rmtree(tmp)


SZENARIEN = [
    ("leeres main", "fn main(): int64 { return 0; }", ()),
    ("@capabilities([system.exit])", "@capabilities([system.exit])\nfn main(): int64 { return 0; }", ()),
    ("@capabilities([fs.read])", "@capabilities([fs.read])\nfn main(): int64 { return 0; }", ()),
    ("@capabilities([network.tcp.connect]) (Proxy)", "@capabilities([network.tcp.connect])\nfn main(): int64 { return 0; }", ()),
    ("Allokator: StrConcat", "fn main(): int64 { var s: pchar := StrConcat(\"a\"c, \"b\"c); return 0; }", ()),
    ("Allokator: Klasse mit new", "type K = class { a: int64; };\nfn main(): int64 { var k: K := new K(); dispose k; return 0; }", ()),
    ("Initialisierer: globale Variable aus Aufruf", "fn f(): int64 { return 7; }\nvar g: int64 := f();\nfn main(): int64 { return g - 7; }", ()),
    ("--runtime-checks: Feldzugriff", "fn main(): int64 { var a: int64[4]; var i: int64 := 2; a[i] := 1; return a[i] - 1; }", ("--runtime-checks",)),
    ("--profile", "fn main(): int64 { return 0; }", ("--profile",)),
]


def laufzeit():
    tmp = tempfile.mkdtemp(prefix="effekt")
    print("| Szenario | Funktion im Erzeugnis | Syscalls (Nummer), Stellen |\n|---|---|---|")
    for titel, quelle, extra in SZENARIEN:
        erz = bau(tmp, quelle + "\n", extra)
        if not erz:
            print("| %s | NICHT GEMESSEN: uebersetzt nicht | |" % titel)
            continue
        je = collections.defaultdict(collections.Counter)
        for f, _, n in stellen(*erz):
            je[f][n] += 1
        for f, c in je.items():
            print("| %s | `%s` | %s |" % (titel, f, ", ".join("%s (%s) x%d" % (nrName(n) if isinstance(n, int) else "?", n, k) for n, k in sorted(c.items(), key=lambda x: str(x[0])))))
    shutil.rmtree(tmp)


def bekannteNummern(liste_md):
    """Nummern, die in einer Tabellenzeile der Liste stehen."""
    s = set()
    for z in open(liste_md, encoding="utf-8"):
        if z.startswith("|"):
            s |= {int(x) for x in re.findall(r"\b\w+ \((\d+)\)", z)}
            m = re.match(r"\| (\d+) \|", z)
            if m:
                s.add(int(m.group(1)))
    return s


def pruefen(liste_md, quelle):
    tmp = tempfile.mkdtemp(prefix="effekt")
    erz = bau(tmp, open(quelle).read())
    if not erz:
        print("FAIL Probe uebersetzt nicht: " + quelle)
        return 1
    bekannt = bekannteNummern(liste_md)
    alle = stellen(*erz)
    offen = [(f, a, n) for f, a, n in alle if n == "unbestimmt" or (n != "dynamisch" and n not in bekannt)]
    for f, a, n in offen:
        print("unbestimmt: %s 0x%x Nummer %s" % (f, a, n))
    print("%d Stellen, %d dynamisch, %d unbestimmt" % (len(alle), sum(1 for x in alle if x[2] == "dynamisch"), len(offen)))
    shutil.rmtree(tmp)
    return 1 if offen or not alle else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["stellen"] and len(a) == 3:
        for f, adr, n in stellen(a[1], a[2]):
            print("%s\t0x%x\t%s" % (f, adr, n))
    elif a == ["laufzeit"]:
        laufzeit()
    elif a == ["stdfs"]:
        stdfs()
    elif a == ["liste"]:
        liste()
    elif a[:1] == ["pruefen"] and len(a) == 3:
        sys.exit(pruefen(a[1], a[2]))
    else:
        sys.exit("Aufruf: effekt_scan.py stellen BINAER MAP | liste | stdfs | laufzeit | pruefen LISTE QUELLE")
