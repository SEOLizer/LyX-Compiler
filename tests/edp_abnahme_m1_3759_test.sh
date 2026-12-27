#!/usr/bin/env bash
# tests/edp_abnahme_m1_3759_test.sh -- #3759 (EDP-09): Abnahmematrix M1
# (Konzept 18.1, soweit M1 sie deckt) und die Demo mit vier Builds.
# Jede Zeile prueft den GRUND; keine Fehlfreigabe.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, M1-Abnahme nicht gelaufen"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P="$ROOT/tools/evidence_check.py"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

lauf() { printf '%s\n' "$1" > c.lyx; rm -f c r.json; timeout 120 "$LYXC" "--std-path=$ROOT" c.lyx -o c --evidence-report r.json > log 2>&1; }
# feld <kind> <feld>: Wert aus dem Bericht
feld() { python3 -I -c 'import json,sys
for p in json.load(open("r.json"))["obligations"]:
  if p["kind"]==sys.argv[1]: print(p[sys.argv[2]])' "$1" "$2"; }
# abweisen <name> <programm> <text>: kein Erzeugnis, kein Bericht, Grund genannt
abweisen() {
  if ! lauf "$2" && [ ! -e c ] && [ ! -e r.json ] && grep -qF -- "$3" log; then ok; else no "$1" "$(grep -m3 -E 'PERF|error' log)"; fi
}
M='fn main(): int64 { return f(0) * 0; }'

# 1 Reine Funktion ohne Heap: PASS mit STATIC_BOUND
lauf "@no_heap @no_network fn f(a: int64): int64 { return a + 1; }
$M"
[ "$(feld no_heap status) $(feld no_heap evidence_kind)" = "PASS STATIC_BOUND" ] && ok || no "reine Funktion" "$(head -3 log)"
# 2 Allokation nur im Fehlerpfad
abweisen "Allokation im Fehlerpfad" "@no_heap fn f(a: int64): int64 { if (a > 100) { return StrLen(IntToStr(a)); } return a; }
$M" "LYX-PERF-002: f: @no_heap verletzt"
# 3 Unbekannter externer Aufruf
abweisen "externer Aufruf" "@cap(system.exit)
extern fn fremd(x: int64): int64 link \"libc.so.6\";
@no_heap fn f(a: int64): int64 { return fremd(a); }
$M" "LYX-PERF-003"
# 4 Rekursion ohne Tiefengrenze: keine Stapelzusage
abweisen "Rekursion" "@performance(max_stack: 100000) fn f(a: int64): int64 { if (a > 0) { return f(a - 1); } return a; }
$M" "Rekursion ueber f"
# 5/6 exakt ausgeschoepft = PASS; ein Byte weniger = UNPROVEN, nicht FAIL
st() { echo "fn h(x: int64): int64 { var a: int64[9]; a[0] := x; return a[0]; }
@performance(max_stack: $1) fn f(a: int64): int64 { $2 return h(a); }
$M"; }
lauf "$(st 100000 '')"; W="$(feld max_stack value)"
lauf "$(st "$W" '')"
[ "$(feld max_stack status)" = PASS ] && ok || no "exaktes Limit" "Wert $W: $(head -3 log)"
abweisen "Schranke ueber Limit" "$(st $((W-1)) '')" "(obere Schranke, Status UNPROVEN)"
# 7 Nachtraeglich eingefuegter Laufzeithelfer: dieselbe Grenze muss jetzt reissen
hf() { echo "@performance(max_stack: $1) fn f(a: int64): int64 { $2 return a; }
$M"; }
lauf "$(hf 100000 '')"; L="$(feld max_stack value)"
lauf "$(hf "$L" '')" && ok || no "Grenze ohne Helfer" "$(head -3 log)"
abweisen "Laufzeithelfer neu bilanziert" "$(hf "$L" 'PrintInt(a);')" "max_stack $L B ueberschritten"
# 8 Synthetischer Bericht in Release
lauf "@no_heap fn f(a: int64): int64 { return a; }
$M"
python3 -I -c 'import json;b=json.load(open("r.json"));b["synthetic"]=True;json.dump(b,open("s.json","w"))'
printf '{"target_profile":"linux-x86_64","required":["c.f/no_heap"]}' > p.json
timeout 300 python3 -I "$P" s.json c --release p.json -- "$LYXC" "--std-path=$ROOT" c.lyx > aus 2>&1
[ $? = 1 ] && grep -q 'LYX-EVID-007' aus && ok || no "synthetisch" "$(head -3 aus)"

# Demo: vier Builds, und jede Fassung traegt die Behauptung wirklich
if LYXC="$LYXC" timeout 900 "$ROOT/tools/edp_demo.sh" "$TMP/demo" > demo.log 2>&1; then ok; else no "Demo" "$(grep FAIL demo.log)"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
