#!/usr/bin/env python3
# tools/pc_inventur.py -- #3728: Stackrahmen, Allokationen, Abbildlayout und
# Variantenschalter am Erzeugnis messen (Linux x86-64).
#   pc_inventur.py stack | heap | layout | schalter | pruefungen
import hashlib, os, re, shutil, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import effekt_scan
from cap_inventur import ROOT, LYXC

D = tempfile.mkdtemp(prefix="pc")


def bau(quelle, *extra):
    q, a = os.path.join(D, "p.lyx"), os.path.join(D, "p")
    open(q, "w").write(quelle + "\n")
    if os.path.exists(a):
        os.remove(a)
    r = subprocess.run([LYXC, q, "--std-path=" + ROOT, "--map-file", "-o", a, *extra], capture_output=True, text=True, errors="replace", timeout=120)
    z = [l for l in (r.stdout + r.stderr).splitlines() if re.match(r"(error|codegen error|sema error|Parse error)|.*: sema error", l)]
    return (a if r.returncode == 0 else None), (z[0] if z else "")


def funktion(binaer, name):
    """Befehle der Funktion `name` laut Karte."""
    sym = effekt_scan.karte(binaer + ".map")
    for i, (a, n) in enumerate(sym):
        if n == name:
            bis = sym[i + 1][0] if i + 1 < len(sym) else None
            if bis is None:
                m = re.search(r"\.text\s+0x([0-9a-f]+)\s+(\d+)", open(binaer + ".map").read())
                bis = int(m.group(1), 16) + int(m.group(2))
            out = subprocess.run(["objdump", "-D", "-b", "binary", "-mi386:x86-64", "-Mintel", "-z", "--no-show-raw-insn",
                                  "--adjust-vma=0x%x" % (a & ~0xFFFFF), "--start-address=0x%x" % a, "--stop-address=0x%x" % bis, binaer],
                                 capture_output=True, text=True).stdout
            return [t.strip() for t in re.findall(r"^\s*[0-9a-f]+:\t(.*)$", out, re.M)], bis - a
    return [], 0


def rahmen(binaer, name):
    bef, laenge = funktion(binaer, name)
    sub = next((int(m.group(1), 16) for b in bef for m in [re.match(r"sub\s+rsp,(0x[0-9a-f]+)", b)] if m), 0)
    vor = []
    for b in bef:
        if b.startswith("sub ") and "rsp" in b:
            break
        vor.append(b)
    pushes = [b.split()[-1] for b in vor if b.startswith("push")]
    tief = [b for b in bef if re.search(r"\[rsp-0x", b)]
    return sub, pushes, len([b for b in bef if b.startswith("push")]), tief, laenge


def kleinsteSchranke(vorlage):
    """Kleinstes N, mit dem @stack_limit(N) uebersetzt (None: nie)."""
    lo, hi = 1, 1 << 20
    if not bau(vorlage.replace("LIMIT", "@stack_limit(%d)" % hi))[0]:
        return None
    while lo < hi:
        m = (lo + hi) // 2
        if bau(vorlage.replace("LIMIT", "@stack_limit(%d)" % m))[0]:
            hi = m
        else:
            lo = m + 1
    return lo


M = "\nfn main(): int64 { return f(1) * 0; }"
STACK = [
    ("ohne Locals", "LIMIT fn f(x: int64): int64 { return x; }" + M),
    ("ein int64-Local", "LIMIT fn f(x: int64): int64 { var a: int64 := x; return a; }" + M),
    ("fuenf int64-Locals", "LIMIT fn f(x: int64): int64 { var a: int64 := x; var b: int64 := a+1; var c: int64 := b+1; var d: int64 := c+1; var e: int64 := d+a+b+c; return e; }" + M),
    ("Array int64[32] (256 B)", "LIMIT fn f(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }" + M),
    ("Array int64[256] (2048 B)", "LIMIT fn f(x: int64): int64 { var a: int64[256]; a[x] := 1; return a[x]; }" + M),
    ("Array int64[257] (2056 B)", "LIMIT fn f(x: int64): int64 { var a: int64[257]; a[x] := 1; return a[x]; }" + M),
    ("Helfer mit int64[200]", "fn g(x: int64): int64 { var a: int64[200]; a[x] := 1; return a[x]; }\nLIMIT fn f(x: int64): int64 { return g(x); }" + M),
    ("Kette f -> g -> h, je int64[100]", "fn h(x: int64): int64 { var a: int64[100]; a[x] := 1; return a[x]; }\nfn g(x: int64): int64 { var a: int64[100]; a[x] := h(x); return a[x]; }\nLIMIT fn f(x: int64): int64 { var a: int64[100]; a[x] := g(x); return a[x]; }" + M),
    ("Aufruf mit 9 Argumenten", "fn g(a: int64, b: int64, c: int64, d: int64, e: int64, f2: int64, g2: int64, h: int64, i: int64): int64 { return i; }\nLIMIT fn f(x: int64): int64 { return g(x,x,x,x,x,x,x,x,x); }" + M),
]


def stack():
    print("| Fall | `sub rsp` | `push` im Prolog | `push` im Rumpf | Zugriff unter `rsp` | kleinstes uebersetzbares `@stack_limit` |\n|---|---:|---|---:|---|---:|")
    for t, v in STACK:
        a, z = bau(v.replace("LIMIT", ""))
        if not a:
            print("| %s | NICHT GEMESSEN: %s | | | | |" % (t, z))
            continue
        sub, vor, alle, tief, _ = rahmen(a, "f")
        print("| %s | %d | %s | %d | %s | %s |" % (t, sub, ", ".join(vor) or "-", alle - len(vor), "ja" if tief else "nein", kleinsteSchranke(v)))


HEAP = [
    ("String-Literal", "var s: pchar := \"abc\"c; PrintStr(s);"),
    ("StrConcat", "var s: pchar := StrConcat(\"a\"c, \"b\"c); PrintStr(s);"),
    ("StrCopy", "var s: pchar := StrCopy(\"a\"c); PrintStr(s);"),
    ("StrSub", "var s: pchar := StrSub(\"abc\"c, 0, 2); PrintStr(s);"),
    ("IntToStr", "var s: pchar := IntToStr(42); PrintStr(s);"),
    ("PrintInt", "PrintInt(42);"),
    ("PrintFloat", "PrintFloat(1.5);"),
    ("Array int64[32] lokal", "var a: int64[32]; a[x] := 1;"),
    ("Array int64[512] lokal", "var a: int64[512]; a[x] := 1;"),
    ("array<int64> mit push", "var a: array<int64>; push(a, 1);"),
    ("new Klasse", "var k: K := new K(); dispose k;"),
    ("Klasse als Interface", "var k: K := new K(); var i: I := k; i.m(); dispose k;"),
    ("Lambda ohne Erfassung", "var r: int64 := ruf(fn(y: int64): int64 { return y + 1; });"),
    ("panic-Pfad", "panic(\"p\"c);"),
    ("assert-Fehlschlag", "assert(x == 0);"),
    ("StrNew", "var s: pchar := StrNew(16);"),
    ("std.alloc alloc", "var m: int64 := alloc(64);"),
]
KOPF = "import std.alloc;\ntype I = interface { fn m(): void; };\ntype K = class implements I { a: int64; fn m(): void { self.a := 1; } };\nfn ruf(h: fn(int64): int64): int64 { return h(1); }\n"


def heap():
    def zahl(rumpf):
        a, z = bau(KOPF + "fn f(x: int64): void { %s }\nfn main(): int64 { f(1); return 0; }" % rumpf)
        if not a:
            return None, z
        log = os.path.join(D, "spur")
        r = subprocess.run(["strace", "-f", "-o", log, "-e", "trace=mmap,brk", a], capture_output=True, timeout=30)
        return len([l for l in open(log, errors="replace") if re.search(r"\b(mmap|brk)\(", l)]), r.returncode
    basis, _ = zahl("")
    print("Grundlinie (leeres `f`): %d Aufrufe von `mmap`/`brk`.\n\n| Konstrukt | zusaetzliche `mmap`/`brk` | Exit |\n|---|---:|---:|" % basis)
    for t, r in HEAP:
        n, rc = zahl(r)
        print("| %s | %s | %s |" % (t, n - basis if n is not None else "NICHT GEMESSEN: " + rc, rc if n is not None else "-"))


DEMO = "fn calculate(data: int64[32]): int64 {\n  var x: int64 := 0;\n  var i: int64 := 0;\n  while (i < 32) {\n    x := x ^ data[i];\n    i := i + 1;\n  }\n  return x;\n}\n"
DEMOMAIN = "fn main(): int64 {\n  var d: int64[32];\n  var i: int64 := 0;\n  while (i < 32) { d[i] := i * i * 31 + 5; i := i + 1; }\n  PrintInt(calculate(d));\n  return 0;\n}\n"


def layout():
    a, z = bau("con TAB: int64 := 0x0A0B0C0D0E;\nvar gross: int64[4096];\nvar wert: int64 := 0x1122334455;\n" + DEMO
               + "fn main(): int64 { PrintStr(\"MARKENTEXT\"c); gross[1] := wert + TAB; return gross[1] * 0; }")
    if not a:
        sys.exit("layout: " + z)
    print("```\n" + subprocess.run(["readelf", "-lW", a], capture_output=True, text=True, env=dict(os.environ, LC_ALL="C")).stdout.split("Program Headers:")[1].strip() + "\n```\n")
    d = open(a, "rb").read()
    karte = open(a + ".map").read()
    kopf = karte.split("Symbole")[0].strip()
    print("`--map-file`:\n\n```\n%s\n```\n" % kopf)
    seg = [(int(x[1], 16), int(x[4], 16), x[6].replace(" ", "")) for x in (re.split(r"\s+", l.strip(), maxsplit=6) for l in
           subprocess.run(["readelf", "-lW", a], capture_output=True, text=True, env=dict(os.environ, LC_ALL="C")).stdout.splitlines() if l.strip().startswith("LOAD"))]
    print("| Gegenstand | Dateiversatz | Segment |\n|---|---:|---|")
    for t, muster in (("Zeichenketten-Literal", b"MARKENTEXT"), ("Konstante `con int64`", (0x0A0B0C0D0E).to_bytes(8, "little")),
                      ("globale Variable mit Anfangswert", (0x1122334455).to_bytes(8, "little"))):
        o = d.find(muster)
        if o < 0:
            print("| %s | nicht als Bytefolge im Abbild | - |" % t)
            continue
        s = next((f for off, fl, f in seg if off <= o < off + fl), "?")
        print("| %s | 0x%x | LOAD %s |" % (t, o, s.split("0x")[0]))


def abdruck(quelle, *extra):
    a, z = bau(quelle, *extra)
    if not a:
        return None, z
    bef, laenge = funktion(a, "calculate")
    aus = subprocess.run([a], capture_output=True, text=True, timeout=30).stdout.strip()
    return (hashlib.sha256("\n".join(bef).encode()).hexdigest()[:12], laenge, len([b for b in bef if "ymm" in b]), len([b for b in bef if "xmm" in b]),
            len([b for b in bef if re.match(r"xor\s", b)]), aus), ""


def schalter():
    q = DEMO + DEMOMAIN
    print("| Variante | Abdruck der Befehle von `calculate` | Bytes | Befehle mit ymm / xmm | `xor`-Befehle | Ausgabe |\n|---|---|---:|---|---:|---|")
    faelle = [("Vorgabe", q, ()), ("--no-opt", q, ("--no-opt",)), ("-O3", q, ("-O3",)), ("-Osafe", q, ("-Osafe",)),
              ("@energy(1)", "@energy(1)\n" + q, ()), ("@energy(5)", "@energy(5)\n" + q, ()), ("--target-energy=5", q, ("--target-energy=5",)),
              ("--target-cpu=avx2", q, ("--target-cpu=avx2",)), ("--target-cpu=avx512", q, ("--target-cpu=avx512",)), ("@cpu(avx2)", "@cpu(avx2)\n" + q, ())]
    for t, quelle, extra in faelle:
        r, z = abdruck(quelle, *extra)
        if r is None:
            print("| %s | NICHT GEMESSEN: %s | | | | |" % (t, z))
        else:
            print("| %s | %s | %d | %d / %d | %d | %s |" % (t, r[0], r[1], r[2], r[3], r[4], r[5]))


PRUEF = [
    ("@stack_limit positiv", "@stack_limit(4096) fn f(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }" + M),
    ("@stack_limit negativ: Rahmen", "@stack_limit(64) fn f(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }" + M),
    ("@stack_limit negativ: Rekursion", "@stack_limit(4096) fn f(x: int64): int64 { if (x > 0) { return f(x - 1); } return 0; }" + M),
    ("@stack_limit negativ: Kette", "fn h(x: int64): int64 { var a: int64[100]; a[x] := 1; return a[x]; }\n@stack_limit(1024) fn f(x: int64): int64 { var a: int64[100]; a[x] := h(x); return a[x]; }" + M),
    ("@stack_limit negativ: Builtin im Rumpf", "@stack_limit(4096) fn f(x: int64): int64 { PrintInt(x); return x; }" + M),
    ("@stack_limit an Methode, Rahmen zu gross", "type K = class { @stack_limit(64)\nfn m(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; } };\nfn main(): int64 { var k: K := new K(); return k.m(1) * 0; }"),
    ("@wcet positiv", "@wcet(10) fn f(x: int64): int64 { var s: int64 := 0; for i := 0 to 9 do { s := s + i; } return s; }" + M),
    ("@wcet negativ: Schranke ueberschritten", "@wcet(9) fn f(x: int64): int64 { var s: int64 := 0; for i := 0 to 9 do { s := s + i; } return s; }" + M),
    ("@wcet negativ: unbekannte Grenze", "@wcet(10) fn f(x: int64): int64 { var s: int64 := 0; for i := 0 to x do { s := s + i; } return s; }" + M),
    ("@wcet negativ: PrintLn", "@wcet(10) fn f(x: int64): int64 { PrintLn(\"a\"c); return 0; }" + M),
    ("@energy positiv", "@energy(5)\nfn f(x: int64): int64 { return x; }" + M),
    ("@energy negativ: Stufe 6", "@energy(6)\nfn f(x: int64): int64 { return x; }" + M),
]


def pruefungen():
    print("| Sonde | Ergebnis | Meldung |\n|---|---|---|")
    for t, q in PRUEF:
        a, z = bau(q)
        print("| %s | %s | %s |" % (t, "uebersetzt" if a else "abgewiesen", re.sub(r" \[Spalte \d+\]", "", z).replace("|", "/")))


if __name__ == "__main__":
    f = {"stack": stack, "heap": heap, "layout": layout, "schalter": schalter, "pruefungen": pruefungen}.get(sys.argv[1] if len(sys.argv) > 1 else "")
    if not f:
        sys.exit("Aufruf: pc_inventur.py stack|heap|layout|schalter|pruefungen")
    f()
    shutil.rmtree(D)
