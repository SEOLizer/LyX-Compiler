#!/usr/bin/env python3
"""#4131: misst das Senkenregister am Uebersetzer.

  ifc_senken_sonde.py [UNIT...]      (LYXC, Vorgabe <Baum>/lyxc; -j ueber JOBS)

Je pchar-Parameter jeder Funktion in tests/ifc_senken_std.txt ein Aufruf mit
einem @confidential-Wert, ein Programm je Unit. Ausgabe je stiller Stelle
`still <unit> <funktion> <index>`; `ohne <unit>`: Unit nicht messbar (Exit 1).
"""
import concurrent.futures, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LYXC = os.environ.get("LYXC") or os.path.join(ROOT, "lyxc")


def stellen(nur):
    units = {}
    for z in open(os.path.join(ROOT, "tests/ifc_senken_std.txt")):
        if z.startswith("#") or not z.strip():
            continue
        unit, fn = z.split()
        if nur and unit not in nur:
            continue
        src = open(os.path.join(ROOT, unit.replace(".", "/") + ".lyx"), errors="replace").read()
        m = re.search(r"^pub (?:extern )?fn " + fn + r"\s*\(([^)]*)\)", src, re.M)
        if not m:
            continue
        ps = [re.sub(r"\s*:=.*", "", p.strip()) for p in m[1].replace("\n", " ").split(",") if p.strip()]
        for j, p in enumerate(ps):
            if re.search(r":\s*pchar$", p):
                units.setdefault(unit, []).append((fn, j, [q.split(":", 1)[1].strip() for q in ps]))
    return units


def programm(unit, aufrufe, klassen):
    z = ["@confidential", "type G = pchar;", f"import {unit};", "fn main(): int64 {", '  var g: G := "g"c;']
    rufe = []
    for k, (fn, j, typen) in enumerate(aufrufe):
        args = []
        for i, t in enumerate(typen):
            if i == j:
                args.append("g")
            elif t == "pchar":
                args.append('"x"c')
            elif t == "bool":
                args.append("false")
            elif re.match(r"u?int(8|16|32|64)?$", t):
                args.append("0")
            elif t in ("f64", "f32"):
                args.append("0.0")
            else:
                z.append(f"  var a{k}_{i}: {t}" + (f" := new {t}();" if t in klassen else ";"))
                args.append(f"a{k}_{i}")
        rufe.append(f"  {fn}({', '.join(args)});")
    erste = len(z) + 1
    return "\n".join(z + rufe + ["  return 0;", "}", ""]), erste


def messe(unit, aufrufe, tmp):
    klassen = set()
    pfad = os.path.join(tmp, unit.replace(".", "_") + ".lyx")
    while True:
        text, erste = programm(unit, aufrufe, klassen)
        open(pfad, "w").write(text)
        r = subprocess.run(["bash", "-c", 'ulimit -v 8000000; exec "$0" "$@"', LYXC, pfad,
                            "--std-path=" + ROOT, "--flow=explicit", "-o", pfad + ".bin"],
                           capture_output=True, text=True, errors="replace", timeout=900, cwd=tmp)
        log = r.stdout + r.stderr
        m = re.search(r"Klassentyp ohne Startwert.*'(\w+)'", log)
        if m and m[1] not in klassen:
            klassen.add(m[1])
            continue
        break
    if "IFC-Profil" not in log and not re.search(r"^LYX-", log, re.M):
        return ["ohne " + unit]
    name = re.escape(os.path.basename(pfad))
    aus = []
    for k, (fn, j, _) in enumerate(aufrufe):
        ms = re.findall(rf"^LYX-FLOW-\d+ \S*{name}:{erste + k}:\S+ (.*)$", log, re.M)
        # "unbekannter Herkunft" meint die uebrigen Argumente, nicht das Geheimnis
        if all("unbekannter Herkunft" in t for t in ms):
            aus.append(f"still {unit} {fn} {j}")
    return aus


def main():
    units = stellen(set(sys.argv[1:]))
    n = sum(len(a) for a in units.values())
    with tempfile.TemporaryDirectory() as tmp, \
            concurrent.futures.ThreadPoolExecutor(int(os.environ.get("JOBS", "4"))) as ex:
        aus = [z for l in ex.map(lambda u: messe(u, units[u], tmp), sorted(units)) for z in l]
    for z in aus:
        print(z)
    print(f"Stellen {n} Units {len(units)}")
    return 1 if n == 0 or any(z.startswith("ohne ") for z in aus) else 0


if __name__ == "__main__":
    sys.exit(main())
