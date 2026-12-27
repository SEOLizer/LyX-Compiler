#!/usr/bin/env bash
# tests/pc_bericht_3736_test.sh -- #3736: Freigabe nur fuer genau das gepruefte
# Abbild. --perf-report schreibt lyx.evidence/1.0, --explain-performance nennt
# Wert, Grenze und Status, tools/evidence_check.py weist alte, unvollstaendige,
# fremd versionierte, synthetische und veraenderte Stuecke ab.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
P="$ROOT/tools/evidence_check.py"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
bau() { "$LYXC" --std-path="$ROOT" -I "$TMP" c.lyx -o "$1" "${@:2}" > log 2>&1; }
pruef() { # name, erwarteter rc, erwartete erste Zeile, Argumente
  local n=$1 rc=$2 w=$3; shift 3
  python3 "$P" "$@" > p.out 2>err; local r=$?
  if [ $r = $rc ] && head -1 p.out | grep -q "^$w"; then ok; else no "$n" "rc=$r $(head -1 p.out)"; fi
}

printf 'unit lib;\npub fn h(x: int64): int64 { return x + 1; }\n' > lib.lyx
printf 'import lib;\n@performance(max_stack: 4096, max_heap: 0, max_code_size: 4096)\nfn f(x: int64): int64 { return h(x); }\nfn main(): int64 { return f(1) * 0; }\n' > c.lyx
bau a --perf-report r.json && [ -s r.json ] && ok || no "--perf-report" "$(grep -m2 error log)"
V=$(python3 -c 'import json;print(json.load(open("r.json"))["compiler"]["version"])')
pruef "frei" 0 OK r.json a --freigabe "$V"
pruef "fremde Version" 1 STALE r.json a --freigabe 0.0.1A
python3 - <<'PY'
import json
b=json.load(open("r.json"))
for n,f in (("synth.json",lambda c:c.update(synthetic=True)),
            ("kurz.json",lambda c:c["obligations"][0].pop("value"))):
    c=json.loads(json.dumps(b)); f(c); json.dump(c,open(n,"w"))
c=json.loads(json.dumps(b)); p=c["obligations"][0]; p["status"]="UNPROVEN"; c["open_obligations"]=[p["id"]]
json.dump(c,open("unproven.json","w"))
PY
pruef "synthetic: true" 2 ERROR synth.json a --freigabe "$V"
pruef "unvollstaendig" 2 ERROR kurz.json a --freigabe "$V"
pruef "UNPROVEN sperrt" 1 GESPERRT unproven.json a --freigabe "$V"
python3 -c 'import json;b=json.load(open("r.json"));b["obligations"]=[];b["open_obligations"]=[];json.dump(b,open("leer.json","w"))'
pruef "ohne Verpflichtung" 1 GESPERRT leer.json a --freigabe "$V"
# Trampolin: veraendertes Byte im Abbild
cp a t; printf '\xcc' | dd of=t bs=1 seek=200 conv=notrunc 2>/dev/null
pruef "veraendertes Abbild" 1 STALE r.json t --freigabe "$V"
grep -q LYX-PERF-006 err && ok || no "LYX-PERF-006" "$(cat err)"
# geaenderte Bibliothek bei gleichem Funktionsnamen
printf 'unit lib;\npub fn h(x: int64): int64 { return x + 2; }\n' > lib.lyx
bau a
pruef "Bibliothek geaendert" 1 STALE r.json a --freigabe "$V"
# Erklaerung: bestanden und gescheitert
bau e --explain-performance
grep -q 'performance: f max_stack Wert [0-9]* B, Grenze 4096 B, PASS, STATIC_BOUND' log && ok || no "explain PASS" "$(grep -m3 perf log)"
sed -i 's/max_stack: 4096/max_stack: 8/' c.lyx; bau e2 --explain-performance
[ $? != 0 ] && [ ! -e e2 ] && grep -q 'max_stack Wert [0-9]* B, Grenze 8 B, UNPROVEN' log && ok || no "explain UNPROVEN" "$(grep -m3 perf log)"
# verletzt (exakter Wert) heisst FAIL, nicht UNPROVEN; beide brechen den Build
sed -i 's/max_stack: 8, max_heap: 0, max_code_size: 4096/max_code_size: 1, scope: "local"/' c.lyx; bau e3 --explain-performance
[ $? != 0 ] && grep -q 'max_code_size Wert [0-9]* B, Grenze 1 B, FAIL' log && ok || no "explain FAIL" "$(grep -m3 perf log)"
bau z --perf-raport=x; [ $? != 0 ] && ok || no "vertippter Schalter" "angenommen"

# dynamisch gelinkt: der Schreiber patcht die GOT-Aufrufe, das ist kein Befund
printf '@cap(system.exit)\nextern fn abs(x: int64): int64 link "libc.so.6";\n@performance(max_stack: 4096) fn f(x: int64): int64 { return x; }\nfn main(): int64 { return f(abs(0)); }\n' > dyn.lyx
"$LYXC" --std-path="$ROOT" dyn.lyx -o dyn > dyn.log 2>&1 && ./dyn && ok || no "dynamisches Abbild" "$(grep -m1 error dyn.log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
