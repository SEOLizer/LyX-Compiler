"""Runner: Identitaet, Umgebung, gepaarte Messung, Validierung, Ergebnisordner.

Der Runner besitzt die Zeitmessung nicht selbst: der Fall misst im Prozess
(kernel_ns); der Runner prueft jede Ausgabe vollstaendig gegen das Orakel.
Fehler werden nie zu einer Zeit: ein ungueltiger Lauf bricht mit Exit 2 ab.
"""
import hashlib, json, os, random, shutil, subprocess, sys, time
from pathlib import Path

from . import stats
from .oracle import ORACLES

ROOT = Path(__file__).resolve().parent.parent
CASES = Path(__file__).resolve().parent / "cases"
RESULTS = Path(__file__).resolve().parent / "ergebnisse"
SCHEMA = "lyxc.bench/1"
PROFILES = {  # profil: (Warmlaufpaare, Messpaare, ausschliesslich Hinweis?)
    "quick": (2, 6, True), "ci": (2, 10, True),
    "nightly": (2, 20, False), "release": (2, 20, False),
}


class Invalid(Exception):
    """Falsche Ausgabe, Crash, fehlendes Artefakt: kein Leistungsurteil."""


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def sh(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def find_lyxc(arg=None):
    cand = arg or os.environ.get("LYXC") or str(ROOT / "lyxc")
    p = shutil.which(cand) if os.sep not in cand else cand
    if not p or not os.access(p, os.X_OK):
        raise SystemExit(f"lyxc nicht gefunden oder nicht ausfuehrbar: {cand} (--lyxc/LYXC setzen)")
    return os.path.realpath(p)


def identity(path):
    v = sh([path, "--version"]).stdout.strip().splitlines()
    return {"path": path, "sha256": sha256(path), "version": v[0] if v else None}


def read(path, default=None):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return default


def environment():
    """Maschinenprofil. Fehlende Sensoren: null (kein stilles Weglassen)."""
    cpu = next((l.split(":", 1)[1].strip() for l in read("/proc/cpuinfo", "").splitlines()
                if l.startswith("model name")), None)
    quota = read("/sys/fs/cgroup/cpu.max")
    return {
        "cpu_model": cpu, "affinity": sorted(os.sched_getaffinity(0)),
        "cpu_count": os.cpu_count(), "cgroup_cpu_max": quota,
        "governor": read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"),
        "no_turbo": read("/sys/devices/system/cpu/intel_pstate/no_turbo"),
        "loadavg": read("/proc/loadavg"), "kernel": os.uname().release,
        "python": sys.version.split()[0], "perf": shutil.which("perf"),
        "timer_resolution_ns": int(time.clock_getres(time.CLOCK_MONOTONIC) * 1e9),
        "commit": sh(["git", "-C", str(ROOT), "rev-parse", "HEAD"]).stdout.strip() or None,
        "dirty": bool(sh(["git", "-C", str(ROOT), "status", "--porcelain", "--", "bench"]).stdout.strip()),
    }


def schedule(pairs, seed):
    """Gleich viele AB- und BA-Paare, zufaellig angeordnet; Seed wird gespeichert."""
    orders = ["AB"] * ((pairs + 1) // 2) + ["BA"] * (pairs // 2)
    random.Random(seed).shuffle(orders)
    return orders


def check_output(out, expected, elements):
    """Vollvergleich. Liefert (kernel_ns, ...) oder wirft Invalid mit erster Abweichung."""
    lines = out.splitlines()
    if len(lines) < 2 or not lines[0].startswith("kernel_ns=") or not lines[1].startswith("elements="):
        raise Invalid("Kopfzeilen kernel_ns=/elements= fehlen")
    ns, el = int(lines[0].split("=")[1]), int(lines[1].split("=")[1])
    if el != elements:
        raise Invalid(f"Nenner {el} != erwartet {elements}")
    if ns <= 0:
        raise Invalid(f"Dauer nicht positiv: {ns}")
    got = lines[2:]
    if len(got) != len(expected):
        raise Invalid(f"{len(got)} Elemente statt {len(expected)}")
    for i, (g, e) in enumerate(zip(got, expected)):
        if g != str(e):
            raise Invalid(f"Element {i}: erhalten {g}, erwartet {e}")
    return ns


def run_case(case_id, lyxc, base, profile, seed, cpu, outdir=None):
    case = json.loads((CASES / case_id / "case.json").read_text())
    warm, pairs, hint = PROFILES[profile]
    length = case["parameters"]["length"]
    rounds = case["profile_rounds"][profile]
    elements = length * rounds
    expected = [str(x) for x in ORACLES[case["oracle"]](length, rounds)]
    run_id = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime()) + f"-{case_id}-{profile}"
    out = Path(outdir) if outdir else RESULTS / run_id
    out.mkdir(parents=True)
    env = environment()
    cpu = env["affinity"][-1] if cpu is None else cpu
    if cpu not in env["affinity"]:
        raise SystemExit(f"CPU {cpu} nicht in der Affinitaet {env['affinity']}")
    variants = {"B": identity(lyxc)}
    if base:
        variants["A"] = identity(base)
    env["toolchains"], env["pinned_cpu"] = variants, cpu

    src = CASES / case_id / case["source"]
    for v, ident in variants.items():
        exe = out / f"bin-{v}"
        r = sh([ident["path"], f"--std-path={ROOT}", str(src), "-o", str(exe)], cwd=ROOT)
        if r.returncode != 0 or not exe.exists():
            raise Invalid(f"Build {v} fehlgeschlagen: {r.stdout[-300:]}{r.stderr[-300:]}")
        ident["artifact_sha256"] = sha256(exe)
        ident["artifact_bytes"] = exe.stat().st_size
    steps = []  # (phase, paar, variante)
    for p, o in enumerate(schedule(warm, seed)):
        steps += [("warmup", p, v) for v in (o if base else "B") if v in variants]
    orders = schedule(pairs, seed + 1)
    for p, o in enumerate(orders):
        steps += [("measure", p, v) for v in (o if base else "B") if v in variants]

    plan = {"schema": SCHEMA, "run_id": run_id, "case": case_id, "case_revision": case["revision"],
            "profile": profile, "stats_version": stats.STATS_VERSION, "seed": seed,
            "orders": orders, "warmup_pairs": warm, "pairs": pairs, "parameters":
            {"length": length, "rounds": rounds, "elements": elements}, "delta": case["delta"],
            "family_size_m": 1, "argv": sys.argv, "started_utc": time.strftime("%FT%TZ", time.gmtime())}
    samples = []
    for phase, p, v in steps:
        cmd = ["taskset", "-c", str(cpu), str(out / f"bin-{v}"), str(length), str(rounds)]
        r = sh(cmd, timeout=case["limits"]["timeout_s"])
        if r.returncode != 0:
            raise Invalid(f"{phase} Paar {p} {v}: Exit {r.returncode}")
        ns = check_output(r.stdout, expected, elements)
        samples.append({"run_id": run_id, "case_revision": case["revision"], "variant": v,
                        "pair": p, "phase": phase, "order": orders[p] if phase == "measure" else None,
                        "raw_ns": ns, "unit": "ns", "elements": elements, "exit": 0,
                        "artifact_sha256": variants[v]["artifact_sha256"], "verified": True})
    return out, plan, env, samples, {"oracle": case["oracle"], "elements_checked": len(expected)}


def summarize(plan, samples):
    meas = [s for s in samples if s["phase"] == "measure"]
    by = {}
    for s in meas:
        by.setdefault(s["variant"], {})[s["pair"]] = s["raw_ns"] / s["elements"]
    res = {"stats_version": stats.STATS_VERSION, "unit": "ns/element",
           "absolute_median": {v: stats.median(list(d.values())) for v, d in by.items()},
           "pairs_valid": len(by.get("B", {}))}
    exploratory = PROFILES[plan["profile"]][2]
    if "A" in by:
        if set(by["A"]) != set(by["B"]) or len(by["A"]) != plan["pairs"]:
            res["status"] = "INCOMPLETE"
            return res
        ratios = [by["B"][p] / by["A"][p] for p in sorted(by["A"])]
        res["ratios"] = ratios
        res.update(stats.decide(ratios, plan["delta"], plan["family_size_m"], exploratory))
    else:
        res["status"] = "EXPLORATORY"   # ohne A gibt es nur Absolutwerte
    return res


def write_results(out, plan, env, samples, validation, summary):
    def dump(name, obj):
        (out / name).write_text(json.dumps(obj, indent=1, sort_keys=True) + "\n")
    dump("plan.json", plan); dump("environment.json", env)
    dump("validation.json", validation); dump("summary.json", summary)
    (out / "samples.jsonl").write_text("".join(json.dumps(s, sort_keys=True) + "\n" for s in samples))
    (out / "report.md").write_text(report_md(plan, env, summary))
    for f in out.glob("bin-*"):
        f.unlink()  # Artefakte sind ueber artifact_sha256 belegt; nicht in die Integritaetsliste
    seal(out)


def seal(out):
    names = sorted(f.name for f in out.iterdir() if f.is_file() and f.name not in ("SHA256SUMS", "COMPLETE"))
    sums = "".join(f"{sha256(out / n)}  {n}\n" for n in names)
    (out / "SHA256SUMS").write_text(sums)
    (out / "COMPLETE").write_text(hashlib.sha256(sums.encode()).hexdigest() + "\n")  # zuletzt


def verify(out):
    """Integritaet pruefen: liefert Liste der Fehler (leer = in Ordnung)."""
    out = Path(out)
    if not (out / "COMPLETE").exists():
        return ["COMPLETE fehlt (Lauf unvollstaendig)"]
    sums = (out / "SHA256SUMS").read_text()
    errs = [] if hashlib.sha256(sums.encode()).hexdigest() == (out / "COMPLETE").read_text().strip() \
        else ["SHA256SUMS passt nicht zu COMPLETE"]
    for line in sums.splitlines():
        h, n = line.split("  ", 1)
        if not (out / n).exists() or sha256(out / n) != h:
            errs.append(f"{n}: Pruefsumme weicht ab")
    return errs


def report_md(plan, env, s):
    p = plan["parameters"]
    L = [f"# {plan['case']} ({plan['profile']}) — {s['status']}", "",
         f"Run {plan['run_id']} · {env['cpu_model']} · CPU {env['pinned_cpu']} · governor {env['governor']}",
         f"Arbeit: {p['length']} Elemente x {p['rounds']} Runden = {p['elements']}; gueltige Paare B: {s['pairs_valid']}", ""]
    for v, ident in env["toolchains"].items():
        L.append(f"- {v}: {ident['version']} sha256 {ident['sha256'][:12]} Artefakt {ident['artifact_bytes']} B")
    L.append("")
    for v, m in s["absolute_median"].items():
        L.append(f"- Median {v}: {m:.4f} ns/Element")
    if "R" in s:
        ci = f"[{100*(s['L']-1):+.1f} %, {100*(s['U']-1):+.1f} %]" if s["L"] is not None else "kein Intervall (n zu klein)"
        L += ["", f"Aenderung der Kosten B gegen A: {s['change_pct']:+.2f} % {ci}, n={s['n']}, "
              f"alpha={s['alpha']}, delta={s['delta']}, MAD={s['mad']:.4f}"]
    if plan["profile"] in ("quick", "ci"):
        L += ["", "Schnelllauf: nur Hinweis, keine Leistungsfreigabe."]
    return "\n".join(L) + "\n"


def exit_code(status):
    return {"INVALID": 2, "INCOMPLETE": 3, "INCOMPARABLE": 3, "UNSTABLE": 4, "REGRESSION": 5}.get(status, 0)
