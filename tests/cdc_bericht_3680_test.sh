#!/usr/bin/env bash
# tests/cdc_bericht_3680_test.sh -- #3680: Capability-Teil des Belegberichts, Feld fuer Feld am Wert, reproduzierbar
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null 2>&1 || { echo "HINWEIS: python3 fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
cd "$TMP" || exit 1
ly() { (ulimit -v 8000000; timeout 120 "$LYXC" "$@" -I . --std-path="$ROOT" > log 2>&1); }

cat > a.lyx <<'LYX'
@capabilities([fs.read(path: "/etc")])
@forbid([network])
import std.fs;
fn unbenutzt(): int64 { return 7; }
fn main(): int64 { var b: int64 := alloc(64); if (ReadFile("/etc/hostname"c, b as pchar, 63) > 0) { return 0; } return 1; }
LYX
ly a.lyx --capability-profile=strict --gc-functions -o a || { nok "Bau: $(grep -a 'error\|CDC' log | head -5)"; exit 1; }
[ -f a.caps.json ] && ok "strict schreibt a.caps.json ohne Angabe" || nok "a.caps.json fehlt"
cp a.caps.json erst.json
ly a.lyx --capability-profile=strict --gc-functions -o a
cmp -s erst.json a.caps.json && ok "zweiter Bau: gleiche Bytes" || nok "Bericht nicht reproduzierbar"
ly a.lyx --capability-profile=strict --gc-functions --capability-report=r.json -o a
[ -f r.json ] && ok "--capability-report=<f>" || nok "--capability-report"

cat > pruef.py <<'PY'
import hashlib, json, sys
b = json.load(open("a.caps.json"))
p = [o for o in b["obligations"] if o["kind"] == "capability"]
assert len(p) == 1
o = p[0]; c = o["capability"]
def soll(name, ist, wert):
    print(("PASS " if ist == wert else "FAIL ") + name + ("" if ist == wert else ": %r" % (ist,)))
sha = lambda f: hashlib.sha256(open(f, "rb").read()).hexdigest()
soll("kein Verzeichnis im Bericht", [x for x in [sys.argv[1], sys.argv[2]] if x in open("a.caps.json").read()], [])
soll("Unit-Zeilen verweisen auf das Programm", sorted({o["open"].split(": ")[-1] for o in b["obligations"] if o["kind"] == "capabilities"}), ["a.program/capability"])
soll("Artefakthash", b["subject"]["artifact_sha256"], sha("a"))
soll("Quellhash", [s["sha256"] for s in b["sources"] if s["path"] == "a.lyx"], [sha("a.lyx")])
soll("Abhaengigkeit std.fs", [s["sha256"] for s in b["sources"] if s["path"] == "unit:std.fs"], [sha(sys.argv[1] + "/std/fs.lyx")])
soll("Ziel", b["target_profile"]["name"], "linux-x86_64")
soll("Optionen", "--capability-profile=strict" in b["options"], True)
soll("Status", [o["status"], o["evidence_kind"]], ["PASS", "STATIC_PROOF"])
soll("Version", [c["schema_version"], c["registry"]["groups"], c["abi"], c["profile"], c["result"]],
     [1, ["network@1", "fs.mutate@1"], "x86_64-sysv, linux, static ELF", "strict", "PASS"])
soll("Wurzeln", "main" in c["roots"], True)
soll("A", c["declared"], ["fs.read"])
soll("F", sorted(c["forbidden"])[0].startswith("network."), True)
soll("F vollstaendig", len(c["forbidden"]), 6)
soll("E", c["required"], ["system.exit", "system.memory.heap", "fs.read"])
soll("unbekannt", c["unknown_targets"], [])
soll("angenommen", c["assumed"], [])
soll("entfernt", [c["gc_functions"], "unbenutzt" in c["removed_symbols"], "ReadFile" in c["removed_symbols"]], [True, True, False])
s = c["static_check"]
soll("Quelltextpruefung", s["source"], "PASS")
soll("fertiger Code", [s["finished_code"]["unreadable"], {"symbol": "ReadFile", "syscall": 2} in s["finished_code"]["sites"]], [0, True])
r = c["runtime_policy"]
soll("Laufzeit", [r["installed"], r["seccomp_rights"], r["landlock_abi_min"], r["close_inherited_fds"]],
     [True, ["system.exit", "fs.read"], 3, True])
soll("Pfadregeln", r["path_rules"], [{"right": "fs.read", "path": "/etc"}])
soll("Grenzen genannt", len(r["limits"]) > 0, True)
soll("Tests getrennt", c["tests_executed"], [])
PY
aus=$(timeout 60 python3 -I pruef.py "$ROOT" "$TMP") || nok "Pruefskript: $aus"
echo "$aus"; echo "$aus" | grep -q '^FAIL' && FAIL=1
python3 -I "$ROOT/tools/evidence_check.py" a.caps.json a | grep -q '^OK' && ok "evidence_check" || nok "evidence_check"

# audit: Verstoss bleibt im Bericht als FAIL
printf '@capabilities([system.exit])\nfn main(): int64 { var fd: int64 := open("/etc/hostname"c, 0, 0); return 0; }\n' > v.lyx
if ly v.lyx --capability-profile=audit --capability-report=v.json -o v; then
  python3 -I -c 'import json; o=[o for o in json.load(open("v.json"))["obligations"] if o["kind"]=="capability"][0]; assert o["status"]=="FAIL" and o["capability"]["result"]=="FAIL" and "fs.read" in o["capability"]["required"]' && ok "audit: FAIL im Bericht" || nok "audit: Status"
else nok "audit: $(grep -a error log | head -3)"; fi
if ly v.lyx --capability-report=w.json -o w; then nok "legacy nimmt --capability-report"
else grep -q "braucht --capability-profile" log && ok "legacy ohne Bericht abgewiesen" || nok "legacy: $(tail -3 log)"; fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
