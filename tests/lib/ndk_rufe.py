#!/usr/bin/env python3
"""#3481: aus den extern-Deklarationen der std/android-Units ein Programm bauen,
das jede Funktion ruft; mit --pruefe das Erzeugnis dagegen messen."""
import re, subprocess, sys

UNITS = "input sensor looper native_window native_activity app_glue gles2 asset".split()
# Mindestzahl je Unit, damit eine geleerte Unit nicht still durchgeht.
MINDEST = {"input": 64, "sensor": 32, "looper": 8, "native_window": 19,
           "native_activity": 5, "gles2": 142, "asset": 17}
root = sys.argv[1]
decls = []
for u in UNITS:
    text = open(f"{root}/std/android/{u}.lyx", encoding="utf-8").read()
    found = re.findall(r'^extern fn (\w+)\((.*?)\)(?:\s*:\s*(\w+))?\s+link "([\w.]+)";', text, re.M)
    if len(found) < MINDEST.get(u, 0):
        sys.exit(f"FAIL {u}: {len(found)} Deklarationen, erwartet {MINDEST[u]}")
    if "--max-api" in sys.argv:   # ein Geraet laedt nur, was sein Stand exportiert
        lim = int(sys.argv[sys.argv.index("--max-api") + 1])
        spaet = {n for n, v in re.findall(r'^extern fn (\w+)\(.*// ab API (\d+)', text, re.M) if int(v) > lim}
        found = [d for d in found if d[0] not in spaet]
    decls += found

if "--pruefe" in sys.argv:
    so = sys.argv[sys.argv.index("--pruefe") + 1]
    def re_(opt):
        return subprocess.run(["readelf", "-W", opt, so], capture_output=True, text=True).stdout
    und = {l.split()[-1] for l in re_("--dyn-syms").splitlines() if " UND " in l and len(l.split()) == 8}
    need = set(re.findall(r"NEEDED.*\[(.*?)\]", re_("-d")))
    fehlt = [d[0] for d in decls if d[0] not in und]
    libs = {d[3] for d in decls}
    if fehlt or need != libs:
        sys.exit(f"FAIL fehlende Symbole {fehlt[:5]} DT_NEEDED {sorted(need)} statt {sorted(libs)}")
    print(f"PASS {len(decls)} Funktionen als UND-Symbol, DT_NEEDED {sorted(libs)}")
    sys.exit(0)

def arg(t):
    if t == "int64": return "a"
    if t == "pchar": return '"x"c'
    if t in ("f32", "f64"): return f"(0.0 as {t})"
    if t == "bool": return "false"
    return f"(0 as {t})"

for u in UNITS:
    print(f"import std.android.{u};")
# Eine Funktion je Aufruf-Paket haelt die Rahmen klein.
rufe = []
for name, params, ret, _ in decls:
    a = ", ".join(arg(p.split(":")[1].strip()) for p in params.split(",") if p.strip())
    rufe.append(f"var r{len(rufe)}: {ret} := {name}({a});" if ret else f"{name}({a});")
for i in range(0, len(rufe), 20):
    print(f"fn p{i}(a: int64) {{\n  " + "\n  ".join(rufe[i:i + 20]) + "\n}")
print("@export\nfn probe(a: int64): int64 {\n  if a == 999 {")
for i in range(0, len(rufe), 20):
    print(f"    p{i}(a);")
print("  }\n  return 1;\n}")
