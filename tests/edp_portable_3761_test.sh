#!/usr/bin/env bash
# tests/edp_portable_3761_test.sh -- #3761: @portable nennt Zielprofile, der
# Bericht traegt die Matrix, und Uebersetzen allein ergibt nie PASS.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, @portable nicht geprueft"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P="$ROOT/tools/evidence_check.py"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1
X=linux-x86_64-sysv-v1; A=linux-arm64-aapcs64-v1; R=linux-riscv64-lp64d-v1
M='fn main(): int64 { return f(0) * 0; }'

lauf() { printf '%s\n' "$1" > c.lyx; rm -f c r.json; shift; timeout 120 "$LYXC" "--std-path=$ROOT" c.lyx -o c "$@" --evidence-report r.json > log 2>&1; }
# zeile <profil>: "status|open|domain" der Matrixzeile
zeile() { python3 -I -c 'import json,sys
for p in json.load(open("r.json"))["obligations"]:
  if p["kind"]=="portable:"+sys.argv[1]: print("%s|%s|%s|%s" % (p["status"], p["open"], p["domain"], p["evidence_kind"]))' "$1"; }
hat() { case "$(zeile "$2")" in $3) ok;; *) no "$1" "$(zeile "$2") $(head -3 log)";; esac; }

# 1 Matrix auf x86-64: aktuelles Profil uebersetzt, aber nicht PASS
P1="@portable([\"$X\", \"$A\", \"$R\"]) fn f(a: int64): int64 { return a + 1; }
$M"
lauf "$P1" || no "Bau x86" "$(tail -3 log)"
hat "x86 aktuell" $X "UNPROVEN|in diesem Bau uebersetzt; Verhaltensgleichheit nicht geprueft|isa=x86-64-v1*abi=sysv-amd64*|None"
hat "arm64 offen" $A "UNPROVEN|Profil in diesem Bau nicht geprueft|*abi=aapcs64*|None"
hat "riscv64 offen" $R "UNPROVEN|Profil in diesem Bau nicht geprueft|*abi=lp64d*|None"
# Uebersetzen allein gibt nichts frei
printf '{"target_profile":"linux-x86_64","required":["c.f/portable:%s"]}' $X > pol.json
timeout 300 python3 -I "$P" r.json c --release pol.json -- "$LYXC" "--std-path=$ROOT" c.lyx > aus 2>&1
[ $? = 1 ] && grep -q "c.f/portable:$A: Status UNPROVEN" aus && ok || no "Release gesperrt" "$(head -5 aus)"
# 2 arm64-Bau: dort ist arm64 das aktuelle Profil
lauf "$P1" --target=arm64 || no "Bau arm64" "$(tail -3 log)"
hat "arm64 aktuell" $A "UNPROVEN|in diesem Bau uebersetzt*"
hat "x86 im arm64-Bau" $X "UNPROVEN|Profil in diesem Bau nicht geprueft*"
lauf "$P1" --target=riscv64 || no "Bau riscv64" "$(tail -3 log)"
hat "riscv64 aktuell" $R "UNPROVEN|in diesem Bau uebersetzt*"
# 3 unbekanntes Profil bleibt sichtbar und sperrt
lauf "@portable([\"$X\", \"lyxos-x86_64-v9\"]) fn f(a: int64): int64 { return a; }
$M" || no "Bau unbekannt" "$(tail -3 log)"
hat "unbekanntes Profil" lyxos-x86_64-v9 "UNSUPPORTED|Zielprofil unbekannt|*"
# 4 Profil aus Datei
printf 'id = board-a\nversion = 1\narch = arm64\nabi = aapcs64\n' > board.profile
lauf "@portable([\"board-a\"]) fn f(a: int64): int64 { return a; }
$M" --target=arm64 --target-profile=board.profile || no "Bau Dateiprofil" "$(tail -3 log)"
hat "Dateiprofil" board-a "UNPROVEN|in diesem Bau uebersetzt*|Profil aus --target-profile|None"
lauf "@portable([\"board-a\"]) fn f(a: int64): int64 { return a; }
$M" --target-profile=board.profile || no "Bau Dateiprofil fremd" "$(tail -3 log)"
hat "Dateiprofil anderer Architektur" board-a "UNSUPPORTED|*"
# 5 Architekturnamen und leere Liste
for n in x86_64 arm64 aarch64 riscv64; do
  ! lauf "@portable([\"$n\"]) fn f(a: int64): int64 { return a; }
$M" && grep -q 'LYX-EVID-011.*Architekturnamen' log && ok || no "Architekturname $n" "$(head -3 log)"
done
! lauf "@portable([]) fn f(a: int64): int64 { return a; }
$M" && grep -q 'LYX-EVID-011' log && ok || no "leere Liste" "$(head -3 log)"
# 6 zusammen mit anderen Vertraegen, beide Reihenfolgen: kein Profil geht verloren
for attr in "@portable([\"$X\", \"$A\"]) @performance(max_stack: 500)" "@no_heap @portable([\"$X\", \"$A\"])" "@performance(max_stack: 500) @portable([\"$X\", \"$A\"])"; do
  lauf "$attr fn f(a: int64): int64 { return a; }
$M" || no "Bau $attr" "$(tail -3 log)"
  [ -n "$(zeile $X)" ] && [ -n "$(zeile $A)" ] && ok || no "$attr" "Zeile fehlt"
done
# 7 aus einer .lyu: die Zusage faellt nicht still weg
printf 'unit pl;\n@portable(["%s"])\npub fn g(x: int64): int64 { return x; }\n' $X > pl.lyx
timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit pl.lyx -o pl.lyu > log 2>&1 && ok || no "lyu Bau" "$(grep -m2 error log)"
grep -aq "@portable(\[\"$X\"\])" pl.lyu && ok || no "lyu traegt den Vertrag" "fehlt"
mv pl.lyx pl.weg
printf 'import pl;\nfn main(): int64 { return g(0); }\n' > u.lyx
! timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP" u.lyx -o u > log 2>&1 && grep -q 'Vertrag aus .lyu' log && ok || no "lyu Verbraucher" "$(head -3 log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
