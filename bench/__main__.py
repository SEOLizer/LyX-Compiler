"""python3 -m bench {run,list,doctor,report} — siehe Benchmark-Konzept 1.0, Abschnitt 1."""
import argparse, json, sys, time
from pathlib import Path

from . import runner as R


def cmd_list(_):
    for d in sorted(R.CASES.iterdir()):
        c = json.loads((d / "case.json").read_text())
        print(f"{c['id']:<16} rev {c['revision']}  {c['primary']['unit']:<10} {c['question']}")
    return 0


def cmd_doctor(a):
    env = R.environment()
    lyxc = R.find_lyxc(a.lyxc)
    print("lyxc:    ", R.identity(lyxc))
    for k in ("cpu_model", "affinity", "cgroup_cpu_max", "governor", "no_turbo", "loadavg",
              "timer_resolution_ns", "perf"):
        print(f"{k:<20}{env[k]}")
    warn = []
    if env["governor"] not in ("performance", None):
        warn.append(f"Governor '{env['governor']}': Zeitwerte schwanken stark (nicht aenderbar durch bench)")
    if env["cgroup_cpu_max"] and not env["cgroup_cpu_max"].startswith("max"):
        warn.append(f"CPU-Quota {env['cgroup_cpu_max']}")
    if len(env["affinity"]) < 2:
        warn.append("nur eine CPU in der Affinitaet")
    print("\n".join("WARNUNG: " + w for w in warn) or "keine Warnungen")
    return 0


def cmd_run(a):
    lyxc = R.find_lyxc(a.lyxc)
    base = R.find_lyxc(a.base) if a.base else None
    seed = a.seed if a.seed is not None else int(time.time())
    try:
        out, plan, env, samples, val = R.run_case(a.case, lyxc, base, a.profile, seed, a.cpu, a.out)
    except R.Invalid as e:
        print(f"INVALID: {e}", file=sys.stderr)
        return 2
    summary = R.summarize(plan, samples)
    R.write_results(out, plan, env, samples, val, summary)
    print((out / "report.md").read_text())
    print(f"Ergebnisse: {out}")
    return R.exit_code(summary["status"])


def cmd_report(a):
    errs = R.verify(a.run)
    if errs:
        print("\n".join("FEHLER: " + e for e in errs), file=sys.stderr)
        return 2
    samples = [json.loads(l) for l in (Path(a.run) / "samples.jsonl").read_text().splitlines()]
    plan = json.loads((Path(a.run) / "plan.json").read_text())
    s = R.summarize(plan, samples)
    print(json.dumps(s, indent=1, sort_keys=True))
    return R.exit_code(s["status"])


def main(argv=None):
    p = argparse.ArgumentParser(prog="bench")
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list").set_defaults(f=cmd_list)
    d = sub.add_parser("doctor"); d.add_argument("--lyxc"); d.set_defaults(f=cmd_doctor)
    r = sub.add_parser("run")
    r.add_argument("--case", default="rt.array.u32")
    r.add_argument("--profile", default="quick", choices=sorted(R.PROFILES))
    r.add_argument("--lyxc"); r.add_argument("--base")
    r.add_argument("--seed", type=int); r.add_argument("--cpu", type=int); r.add_argument("--out")
    r.set_defaults(f=cmd_run)
    q = sub.add_parser("report"); q.add_argument("run"); q.set_defaults(f=cmd_report)
    a = p.parse_args(argv)
    return a.f(a)


if __name__ == "__main__":
    sys.exit(main())
