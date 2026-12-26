#!/usr/bin/env bash
# tests/tiefe_ketten_3643_test.sh — #3768/#3643: tiefe Baeume enden definiert.
# Je Form und Ziel: kein Signal, keine Zeitueberschreitung, und bei Ablehnung
# entsteht kein Erzeugnis. Feldketten waren bis 1.3.14B quadratisch (20000
# Glieder: ueber 120 s je Ziel).
set -u
export LC_ALL=C
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
rep() { local i; printf -- "$1%.0s" $(seq 1 "$2"); }
N=20000

{ printf 'type K = class { b: K; };\nfn main(): int64 { var a: K := new K(); var x: K := a'; rep '.b' $N; printf '; return 0; }\n'; } > "$TMP/feld.lyx"
{ printf 'type K = class { fn m(): K { return self; } };\nfn main(): int64 { var a: K := new K(); var x: K := a'; rep '.m()' $N; printf '; return 0; }\n'; } > "$TMP/meth.lyx"
{ printf 'fn main(): int64 { var a: int64 := 1'; rep ' + 1' $N; printf '; return 0; }\n'; } > "$TMP/summe.lyx"
{ printf 'fn main(): int64 { var a: int64 := '; rep '(' $N; printf '1'; rep ')' $N; printf '; return a; }\n'; } > "$TMP/klammer.lyx"
{ printf 'fn main(): int64 { '; rep '{ ' $N; rep '} ' $N; printf 'return 0; }\n'; } > "$TMP/block.lyx"
{ printf 'fn main(): int64 { var a: int64 := 1; if (a == 0) { }'; rep ' else if (a == 0) { }' $N; printf ' return 0; }\n'; } > "$TMP/elseif.lyx"

lauf() { # form ziel erwartet-rc
  rm -f "$TMP/o"
  timeout 100 "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" --target="$2" -o "$TMP/o" > "$TMP/log" 2>&1
  local rc=$?
  if [ "$rc" -ne "$3" ]; then no "$1 $2" "rc=$rc statt $3: $(grep -iE 'error|alloc' "$TMP/log" | head -1)"
  elif [ "$rc" -ne 0 ] && [ -e "$TMP/o" ]; then no "$1 $2" "Ablehnung, aber Erzeugnis vorhanden"
  else ok "$1 $2 (rc=$rc)"; fi
}
for t in linux arm64 riscv; do
  lauf feld "$t" 0
  lauf meth "$t" 0
  lauf summe "$t" 0
  lauf klammer "$t" 1
  lauf block "$t" 1
  lauf elseif "$t" 1
done

# #3768: Inspect auf ein Struct erzeugt synthetische Feldknoten (Index ab
# GEN_SYN_BASIS); der Feldknoten-Merker forderte dafuer 32 TiB an (arm64/riscv).
printf 'type P = struct { a: int64; b: int64; };\nfn main(): int64 { var p: P; Inspect(p); return 0; }\n' > "$TMP/inspect.lyx"
for t in linux arm64 riscv; do lauf inspect "$t" 0; done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
