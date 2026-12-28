#!/usr/bin/env bash
# tests/fdc_pflichten_3774_test.sh -- #3774: FDC-Pflichtliste, Block `fdc` im
# Belegbericht, Nachrechnung und CI-Sperre (B01-B05).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, FDC-Freigabepruefung nicht gelaufen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
P="$ROOT/tools/evidence_check.py"
cd "$TMP" || exit 1

printf 'unit c;\nfn fits(capacity: u64, used: u64, required: u64): bool { return required <= capacity - used; }\nfn main(): int64 { return 0; }\n' > c.lyx
cat > c.fdc <<'E'
model kap version 3
symbol c.fits
input capacity: u64 [0 .. 100] unit bytes
input used: u64 [0 .. 100] unit bytes
input required: u64 [0 .. 100] unit bytes
assume used <= capacity owner "team" source "REQ-12"
trigger required > capacity - used
ensures result == (math(used) + math(required) <= math(capacity))
state Frei, Belegt
initial Frei
event Start, Ende
success Frei Start -> Belegt
ignore Frei Ende "keiner"
reject Belegt Start
success Belegt Ende -> Frei
E
BAU=("$LYXC" --std-path="$ROOT" c.lyx --fdc-model c.fdc)
bau() { "${BAU[@]}" -o c --evidence-report a.json > log 2>&1; }
bau || { no "Bau" "$(tail -3 log)"; exit 1; }

# Richtlinie aus dem Bericht; $1 = Python-Anweisung, die sie verbiegt (p = Liste, r = Richtlinie)
politik() {
  python3 -I - "${2:-a.json}" "$1" <<'E' > r.json
import json, sys
b = json.load(open(sys.argv[1]))
p = [{"id": o["id"], "evidence": ["STATIC_PROOF", "EXHAUSTIVE"]} for o in b["obligations"]]
r = {"target_profile": b["target_profile"]["name"], "required": [], "fdc": {"version": "pilot-1", "obligations": p},
     "accepted_assumptions": [{"text": "used <= capacity", "owner": "team", "source": "REQ-12"}]}
exec(sys.argv[2])
print(json.dumps(r))
E
}
frei() { out="$(python3 "$P" "${1:-a.json}" c --release r.json -- "${BAU[@]}" 2>&1)"; rc=$?; }
erwarte() { # <name> <rc> <text>
  if [ "$rc" -eq "$2" ] && grep -qF -- "$3" <<<"$out"; then ok; else no "$1" "rc=$rc $out"; fi
}

politik 'pass'; frei
erwarte "vollstaendige Liste gibt frei" 0 "OK "
grep -qF "NACHGERECHNET: c.fits/fdc_domain, c.fits/fdc_trigger_1, c.fits/fdc_reactions" <<<"$out" && ok || no "Nachrechnung" "$out"
grep -qF "NICHT NACHGERECHNET (gemeinsame Abhaengigkeit lyxc): c.fits/fdc_ensures_1" <<<"$out" && ok || no "gemeinsame Abhaengigkeit" "$out"
politik 'del p[0]'; frei;                  erwarte "Pflicht entfernt -> unbekannt" 1 "unbekannte Pflicht"
politik 'p.append({"id": "c.fits/fdc_ensures_2", "evidence": ["EXHAUSTIVE"]})'; frei; erwarte "Pflicht fehlt" 1 "verlangte Verpflichtung fehlt: c.fits/fdc_ensures_2"
politik 'p.append(p[0])'; frei;            erwarte "Pflicht doppelt" 1 "Pflicht doppelt"
politik 'r["fdc"]["obligations"] = []'; frei; erwarte "leere Liste" 1 "leere FDC-Pflichtliste"
politik 'del r["fdc"]'; frei;              erwarte "ohne Abschnitt fdc" 1 "ohne Abschnitt fdc"
politik 'p[0]["evidence"] = ["STATIC_BOUND"]'; frei; erwarte "falsche Belegart" 1 "falsche Belegart"
politik 'p[0]["evidence"] = ["TESTED"]'; frei; erwarte "TESTED nicht waehlbar" 2 "fdc-Pflicht braucht"
politik 'pass'
r="$(python3 "$P" a.json c --freigabe "$(python3 -I -c 'import json;print(json.load(open("a.json"))["compiler"]["version"])')")"
case "$r" in "GESPERRT FDC-Pflichten"*) ok;; *) no "--freigabe ohne Liste" "$r";; esac
veraendert() { python3 -I -c 'import json,sys;b=json.load(open("a.json"));exec(sys.argv[1]);json.dump(b,open("s.json","w"))' "$1"; frei s.json; }
veraendert 'b["synthetic"]=True';                      erwarte "synthetisch" 1 "LYX-EVID-007"
veraendert 'b["compiler"]["build_id"]="0:0"';           erwarte "anderer Build, gleiche Version" 1 "STALE"
veraendert 'b["obligations"][0]["fdc"]["witness"]["used"]=7'; erwarte "Zeuge veraendert" 1 "LYX-EVID-006"
veraendert 'del b["obligations"][0]["fdc"]';           erwarte "Block fdc entfernt" 2 "fdc-Zusatz"

# geaenderte Beschreibung bei gleichem Quelltext: STALE (B04)
cp c.fdc c.fdc.alt; echo 'trigger used > 0' >> c.fdc; frei; erwarte "Modell geaendert" 1 "STALE"; cp c.fdc.alt c.fdc

# Nachrechnung widerspricht einem erfundenen Zeugen / einer Luecke im Automaten
python3 -I - "$ROOT/tools" <<'E' && ok || no "Nachrechnung negativ" "siehe oben"
import json, sys, copy
sys.path.insert(0, sys.argv[1]); import evidence_check as n
o = {p["kind"]: p for p in json.load(open("a.json"))["obligations"]}
for art in ("fdc_domain", "fdc_trigger_1", "fdc_reactions"):
    assert n.nachrechnen(o[art]) is True, art
x = copy.deepcopy(o["fdc_domain"]); x["fdc"]["witness"]["used"] = 5      # verletzt used <= capacity
assert n.nachrechnen(x) is False
x = copy.deepcopy(o["fdc_trigger_1"]); x["fdc"]["witness"]["required"] = 0
assert n.nachrechnen(x) is False
x = copy.deepcopy(o["fdc_reactions"]); x["fdc"]["reactions"]["moves"].pop()
assert n.nachrechnen(x) is False
assert n.nachrechnen(o["fdc_ensures_1"]) is None
E

# FAIL sperrt; eine Ausnahme aendert daran nichts
sed -i 's/return required <= capacity - used;/return used + required <= capacity;/' c.lyx
sed -i 's/\[0 \.\. 100\]/[0 .. 18446744073709]/' c.fdc; sed -i 's/18446744073709/9223372036854775807/' c.fdc
bau
politik 'r["exceptions"] = [{"id": o, "owner": "t", "reason": "x", "expires": "2999-01-01"} for o in ["c.fits/fdc_ensures_1"]]'
frei; erwarte "offene FDC-Pflicht trotz Ausnahme gesperrt" 1 "LYX-EVID-004: c.fits/fdc_ensures_1"
grep -qF "AUSNAHME" <<<"$out" && no "Ausnahme ausgewiesen" "$out" || ok

# Helfer aus alter .lyu ohne Metadaten: die Pflicht bleibt offen, die Freigabe gesperrt
printf 'unit h;\npub fn frei(a: u64, b: u64): u64 { return a - b; }\n' > h.lyx
mkdir lyu; "$LYXC" --std-path="$ROOT" --compile-unit --without-objcode h.lyx -o lyu/h.lyu > log 2>&1 || no "lyu" "$(tail -3 log)"
mv h.lyx h.quelle
printf 'unit c;\nimport h;\nfn fits(capacity: u64, used: u64, required: u64): bool { return required <= frei(capacity, used); }\nfn main(): int64 { return 0; }\n' > c.lyx
cp c.fdc.alt c.fdc
BAU+=(-I "$TMP/lyu"); rm -f a.json
if ! bau && grep -qF "aus einer .lyu ohne Objektcode" log && [ ! -e a.json ]; then ok; else no ".lyu ohne Code: kein Bericht" "$(tail -3 log)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
