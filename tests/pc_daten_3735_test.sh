#!/usr/bin/env bash
# tests/pc_daten_3735_test.sh -- #3735: max_rodata und max_static je Vertrag
# (closure/local). Grenze genau besteht, ein Byte darunter nicht; Tabellen
# umgehen das Codebudget nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
lauf() { printf '%s\n' "$1" > c.lyx; rm -f c ev.json; "$LYXC" --std-path="$ROOT" c.lyx -o c --evidence-report ev.json > log 2>&1; }
wert() { # programm art
  lauf "$1" || { echo -1; return; }
  python3 -c 'import json,sys
for o in json.load(open("ev.json"))["obligations"]:
  if o["id"].endswith("/"+sys.argv[1]): print(o["value"])' "$2"
}
gut()    { lauf "$2"; if [ $? = 0 ] && [ -x c ]; then ok; else no "$1" "$(grep -m2 -E 'PERF|error' log)"; fi; }
fehler() { lauf "$2"; if [ $? != 0 ] && [ ! -e c ] && grep -qF -- "$3" log; then ok; else no "$1" "$(grep -m2 -E 'PERF|error' log)"; fi; }

B=1000000
K="con t: int64[1024] := [$(python3 -c 'print(",".join(["7"]*1024))')];"
M='fn main(): int64 { return f(1) * 0; }'
# 100 Byte Code, 8192 Byte Konstanten: nur die Datengrenze lehnt ab
p() { printf '%s\n@performance(%s) fn f(x: int64): int64 { return t[x]; }\n%s' "$K" "$1" "$M"; }
gut    "Code klein genug" "$(p 'max_code_size: 400')"
fehler "rodata zu klein"  "$(p 'max_code_size: 400, max_rodata: 100')" "LYX-PERF-002: f: max_rodata 100"
R=$(wert "$(p "max_rodata: $B")" max_rodata)
[ "$R" -ge 8192 ] && [ "$R" -lt 8300 ] && ok || no "rodata-Wert" "$R"
gut    "rodata genau" "$(p "max_rodata: $R")"
fehler "rodata +1"    "$(p "max_rodata: $((R-1))")" "um 1 B"
# var ist static, nicht rodata
v() { printf 'var t: int64[1024];\n@performance(%s) fn f(x: int64): int64 { return t[x]; }\n%s' "$1" "$M"; }
S=$(wert "$(v "max_static: $B")" max_static)
[ "$S" -ge 8192 ] && ok || no "static-Wert" "$S"
gut    "var: rodata 0"  "$(v 'max_rodata: 0')"
gut    "static genau"   "$(v "max_static: $S")"
fehler "static +1"      "$(v "max_static: $((S-1))")" "um 1 B"
# Daten eines Helfers zaehlen in closure, nicht in local
h() { printf '%s\nfn g(x: int64): int64 { var y: int64 := 0; while (y < x) { y := y + t[x]; } return y; }\n@performance(max_rodata: %s) fn f(x: int64): int64 { return g(x); }\n%s' "$K" "$1" "$M"; }
fehler "Helferdaten closure" "$(h 100)" "max_rodata 100"
gut    "Helferdaten local" "$(h '0, scope: "local"')"
# Literale und Startwert-Zeiger; Laufzeit-Tabellen sind nicht belegbar
l() { printf '%s\n@performance(max_rodata: %s) fn f(x: int64): int64 { return StrLen(s); }\n%s' "var s: pchar := \"$(printf 'a%.0s' $(seq 1 300))\"c;" "$1" "$M"; }
fehler "Zeichenkette ueber Datenzeiger" "$(l 100)" "max_rodata 100"
fehler "pchar-Tabelle" "con s: pchar[2] := [\"abc\"c, \"de\"c];
@performance(max_rodata: $B) fn f(x: int64): int64 { return StrLen(s[x]); }
$M" "LYX-PERF-003"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
