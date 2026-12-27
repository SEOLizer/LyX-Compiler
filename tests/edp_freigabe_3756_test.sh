#!/usr/bin/env bash
# tests/edp_freigabe_3756_test.sh -- #3756: evidence_check.py --release.
# Ausgang ist EIN echter Bericht, der freigegeben wird; je Fall eine Aenderung,
# geprueft wird der GRUND, nicht nur rc != 0.
# LYXC_PRUEFER=<datei> prueft eine veraenderte Kopie des Pruefers (Mutationen,
# tests/edp_pruefer_3757_test.sh).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, Freigabepruefung nicht gelaufen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P="${LYXC_PRUEFER:-$ROOT/tools/evidence_check.py}"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

printf '@no_heap @no_network\nfn f(a: int64): int64 { return a + 1; }\nfn main(): int64 { return f(0) - 1; }\n' > c.lyx
BAU=("$LYXC" "--std-path=$ROOT" c.lyx)
timeout 120 "${BAU[@]}" -o c --evidence-report r.json > log 2>&1 || { echo "FAIL Bau: $(tail -3 log)"; exit 1; }

# richtlinie <datei> <python-ausdruck auf r>
richtlinie() {
  python3 -I -c 'import json,sys
b=json.load(open("r.json"))
ann=[x for p in b["obligations"] for x in p["assumptions"]]
r={"target_profile":"linux-x86_64","required":["c.f/no_heap","c.f/no_network"],"accepted_assumptions":ann}
exec(sys.argv[2])
json.dump(r,open(sys.argv[1],"w"))' "$1" "$2"
}
richtlinie p.json ''
# pruefe <name> <rc> <muster> <bericht> <erzeugnis> <richtlinie> [zusatz...]
pruefe() {
  local n="$1" rc="$2" m="$3" b="$4" e="$5" p="$6"; shift 6
  timeout 300 python3 -I "$P" "$b" "$e" --release "$p" "$@" -- "${BAU[@]}" > aus 2>&1; local ist=$?
  if [ $ist = "$rc" ] && grep -qF -- "$m" aus; then ok; else no "$n" "rc=$ist $(head -5 aus)"; fi
}
# bericht <ziel> <python-anweisung auf b; o["no_heap"] = Verpflichtung>
bericht() {
  python3 -I -c 'import json,sys
b=json.load(open("r.json"))
o={p["kind"]:p for p in b["obligations"]}
exec(sys.argv[2])
assert b!=json.load(open("r.json")), "Aenderung ohne Wirkung"
b["open_obligations"]=[p["id"] for p in b["obligations"] if p["status"]!="PASS"]
json.dump(b,open(sys.argv[1],"w"))' "$1" "$2" || no "Aufbau $2" "Aenderung ohne Wirkung"
}

pruefe "echter Bericht frei" 0 "(0 Ausnahme(n))" r.json c p.json

# manipuliert: je einzeln
bericht m.json 'o["no_heap"]["limit"]=99'
pruefe "Grenze geaendert" 1 "LYX-EVID-006: manipulierter Bericht" m.json c p.json
bericht m.json 'o["no_heap"]["enforcement"]="information"'
pruefe "Durchsetzung entschaerft" 1 "LYX-EVID-006" m.json c p.json
bericht m.json 'b["obligations"]=b["obligations"][1:]'
richtlinie frei.json 'r["required"]=[]'
pruefe "Verpflichtung geloescht" 1 "LYX-EVID-006" m.json c frei.json
bericht m.json 'o["no_network"]["assumptions"]=[]'
pruefe "Annahme geloescht" 1 "LYX-EVID-006" m.json c p.json

# veraltet: je einzeln
bericht s.json 'b["compiler"]["version"]="0.0.1A"'
pruefe "fremde Compiler-Version" 1 "anderer Stand: compiler" s.json c p.json
bericht s.json 'b["sources"][0]["sha256"]="0"*64'
pruefe "fremder Quellstand" 1 "anderer Stand: sources" s.json c p.json
cp c c2; printf '\x00' >> c2
pruefe "anderes Erzeugnis" 1 "anderer Stand: Erzeugnis" r.json c2 p.json
cp c.lyx c.lyx.alt; printf '// neuer Stand\n' >> c.lyx
pruefe "Quelle weitergeschrieben" 1 "LYX-EVID-005: veralteter Bericht" r.json c p.json
cp c.lyx.alt c.lyx

# synthetisch
bericht y.json 'b["synthetic"]=True'
pruefe "synthetisch" 1 "LYX-EVID-007" y.json c p.json

# Nachweisarten erfuellen keine harte Schranke
for art in ESTIMATED MEASURED ASSUMED TESTED; do
  bericht e.json "o['no_heap']['evidence_kind']='$art'"
  pruefe "$art sperrt" 1 "Nachweisart $art erfuellt keine harte Schranke" e.json c p.json
done
bericht e.json 'o["no_heap"].update(status="UNPROVEN")'
pruefe "UNPROVEN sperrt" 1 "c.f/no_heap: Status UNPROVEN" e.json c p.json

# Richtlinie
richtlinie z.json 'r["target_profile"]="linux-arm64"'
pruefe "Zielprofil" 1 "Zielprofil linux-x86_64, verlangt linux-arm64" r.json c z.json
richtlinie q.json 'r["required"].append("c.g/no_heap")'
pruefe "verlangte Verpflichtung fehlt" 1 "LYX-EVID-010: verlangte Verpflichtung fehlt: c.g/no_heap" r.json c q.json
richtlinie n.json 'r["accepted_assumptions"]=[]'
pruefe "Annahme nicht akzeptiert" 1 "LYX-EVID-008" r.json c n.json
richtlinie k.json 'r["ausnahme"]=[]'
pruefe "Tippfehler in der Richtlinie" 2 "unbekannter Schluessel" r.json c k.json

# @verified (#3758): der Sammeleintrag ist Information und sperrt nichts
printf '@verified("lyx.effekte@1")\nfn f(a: int64): int64 { return a + 1; }\nfn main(): int64 { return f(0) - 1; }\n' > c.lyx
timeout 120 "${BAU[@]}" -o c --evidence-report r.json > log 2>&1 || no "Bau verified" "$(tail -3 log)"
richtlinie v.json ''
pruefe "@verified frei" 0 "(0 Ausnahme(n))" r.json c v.json
V="$(python3 -I -c 'import json;print(json.load(open("r.json"))["compiler"]["version"])')"
timeout 60 python3 -I "$P" r.json c --freigabe "$V" > aus 2>&1 && ok || no "@verified mit --freigabe" "$(head -3 aus)"

# Ausnahmen: @stack_limit ist nie PASS (#3820)
printf '@stack_limit(4096) fn f(a: int64): int64 { return a + 1; }\nfn main(): int64 { return f(0) - 1; }\n' > c.lyx
timeout 120 "${BAU[@]}" -o c --evidence-report r.json > log 2>&1 || no "Bau stack_limit" "$(tail -3 log)"
A='r["required"]=["c.f/stack_limit"]; a={"id":"c.f/stack_limit","owner":"Team A","reason":"gemessen","expires":"2999-01-01"}'
richtlinie a0.json "$A"
pruefe "ohne Ausnahme gesperrt" 1 "c.f/stack_limit: Status UNPROVEN" r.json c a0.json
richtlinie a1.json "$A; r['exceptions']=[a]"
pruefe "Ausnahme, als solche ausgewiesen" 0 "AUSNAHME c.f/stack_limit (Status UNPROVEN, kein PASS): Team A, gemessen, bis 2999-01-01" r.json c a1.json
grep -q "(1 Ausnahme(n))" aus && ok || no "Ausnahmenzahl" "$(head -2 aus)"
richtlinie a2.json "$A; a['expires']='2000-01-01'; r['exceptions']=[a]"
pruefe "abgelaufene Ausnahme" 1 "LYX-EVID-009: Ausnahme abgelaufen am 2000-01-01" r.json c a2.json
richtlinie a3.json "$A; del a['owner']; r['exceptions']=[a]"
pruefe "Ausnahme ohne Verantwortlichen" 1 "LYX-EVID-009: Ausnahme ungueltig" r.json c a3.json
richtlinie a4.json "$A; a['id']='c.*'; r['exceptions']=[a]"
pruefe "Ausnahme mit Platzhalter" 1 "ohne Platzhalter" r.json c a4.json
bericht f.json 'o["stack_limit"]["status"]="FAIL"'
pruefe "FAIL nicht ausnehmbar" 1 "c.f/stack_limit: Status FAIL" f.json c a1.json
bericht m.json 'o["stack_limit"]["limit"]=9'
pruefe "Ausnahme deckt keine Faelschung" 1 "LYX-EVID-006" m.json c a1.json

# Zeitlimit
pruefe "Zeitlimit" 1 "LYX-EVID-004: UNPROVEN: Neubau ueberschreitet" r.json c a1.json --timeout 0.001

# Entwicklungsprofil: kein Freigabeurteil, offene Verpflichtungen sichtbar
z="$(timeout 60 python3 -I "$P" r.json c)"
case "$z" in OK*"OFFEN UNPROVEN c.f/stack_limit"*) ok;; *) no "Entwicklungsprofil" "$z";; esac

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
