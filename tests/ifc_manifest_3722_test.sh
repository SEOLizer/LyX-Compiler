#!/usr/bin/env bash
# tests/ifc_manifest_3722_test.sh -- das Buildmanifest ist der Teil `flow` in
# lyx.evidence/1.0: gleiche Eingabe, gleiche Bytes (auch in anderem
# Verzeichnis), Artefakt- und Quellhashes, nie ein striktes Audit aus
# report/explicit (#3722). IFC gibt es nur fuer linux-x86_64.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $(grep -m4 -e LYX -e IFC -e rror "$TMP/p.log")"; FAIL=1; }

lege() { mkdir -p "$1"
  printf '%s\n' 'unit helfer;' 'pub fn zeig(s: pchar) { PrintLn(s); }' > "$1/helfer.lyx"
  printf '%s\n' 'import helfer;' '@confidential' 'type Password = pchar;' '@retention(days: 7)' 'type Notiz = pchar;' \
    'fn main(): int64 { var p: Password := "g"c; var ok: bool := StrEquals(p, "x"c); zeig("fertig"c); return 0; }' > "$1/p.lyx"
  printf '%s\n' '# leer' > "$1/policy"; }
bau() { (cd "$1" && timeout 120 "$LYXC" p.lyx -I . --std-path="$ROOT" -o p --flow="$2" --flow-trust=policy --evidence-report "e-$2.json") > "$TMP/p.log" 2>&1; }

lege "$TMP/a"; lege "$TMP/b/tiefer"
for prof in strict explicit report; do
  bau "$TMP/a" $prof; bau "$TMP/b/tiefer" $prof
  if cmp -s "$TMP/a/e-$prof.json" "$TMP/b/tiefer/e-$prof.json"; then ok "bytegleich_$prof"; else nok "bytegleich_$prof"; fi
done
if python3 -I - "$TMP/a" "$ROOT" <<'EOF' > "$TMP/p.log" 2>&1
import hashlib, json, sys
d = sys.argv[1]
def lies(n):
    t = open(d + "/" + n).read()
    assert d not in t, "Verzeichnis im Bericht"
    return json.loads(t)
def flow(j):
    o = [x for x in j["obligations"] if x["kind"] == "flow"][0]
    return o["status"], o["flow"]
j = lies("e-strict.json")
sha = lambda n: hashlib.sha256(open(d + "/" + n, "rb").read()).hexdigest()
assert j["subject"]["artifact_sha256"] == sha("p")
q = {s["path"]: s["sha256"] for s in j["sources"]}
assert q["p.lyx"] == sha("p.lyx") and q["unit:helfer"] == sha("helfer.lyx") and q["flow-trust"] == sha("policy"), q
s, f = flow(j)
assert s == "PASS" and f["strict_audit"] is True and f["profile"] == "strict" and f["policy_version"] == 2, (s, f)
assert f["checked_units"] == sorted(f["checked_units"]) and "p.lyx" in f["checked_units"] and "helfer" in " ".join(f["checked_units"]), f
assert any(r.startswith("label ") and "days=7" in r for r in f["runtime_requirements"]), f
assert "timing" in f["uncovered_channels"] and "control_flow" not in f["uncovered_channels"], f
s, f = flow(lies("e-explicit.json"))
assert f["strict_audit"] is False and "control_flow" in f["uncovered_channels"], f
s, f = flow(lies("e-report.json"))
assert s == "UNPROVEN" and f["strict_audit"] is False and f["profile"] == "report", (s, f)
EOF
then ok inhalt; else nok "inhalt $(tail -3 "$TMP/p.log")"; fi

# nichts gekennzeichnet: steht im Bericht, nie PASS
printf 'fn main(): int64 { return 0; }\n' > "$TMP/a/p.lyx"
bau "$TMP/a" strict
if python3 -I -c 'import json,sys
o=[x for x in json.load(open(sys.argv[1]))["obligations"] if x["kind"]=="flow"][0]
assert o["status"]=="UNPROVEN" and o["flow"]["strict_audit"] is False and o["flow"]["checked_units"]==[]' "$TMP/a/e-strict.json" 2>/dev/null; then ok ohne_kennzeichnung; else nok ohne_kennzeichnung; fi
# Der Pruefer nimmt den Bericht mit flow-Zusatz an (er brach frueher mit ERROR ab).
bau "$TMP/a" explicit
if (cd "$TMP/a" && timeout 60 python3 -I "$ROOT/tools/evidence_check.py" e-explicit.json p) > "$TMP/p.log" 2>&1; then ok pruefer_flow; else nok pruefer_flow; fi
exit $FAIL
