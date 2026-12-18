#!/usr/bin/env bash
# tests/sema_bereich_3530_test.sh -- #3530: konstante Argumente gegen Bereichstypen an
# importierten Parametern (Funktion, Methode, Konstruktor) und an geerbten Methoden
# (importiert und in derselben Datei). Beide Seiten: passende Werte uebersetzen.
set -u
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
cat > "$T/lib3530.lyx" <<'EOF2'
unit lib3530;
pub type P = int64 range 1..100;
pub type B = class { v: int64; fn Create(x: P) { self.v := x; } fn M(p: P) { self.v := p; } };
pub type K = class extends B { fn N() {} };
pub fn F(p: P): int64 { return p; }
EOF2
pruefe() {  # pruefe <name> <rumpf> <soll: melden|still>
  printf 'import lib3530;\ntype Q = int64 range 1..10;\ntype C = class { fn G(q: Q) {} fn Create(q: Q) {} };\ntype D = class extends C { fn H() {} };\nfn main(): int64 {\n  var b: B := new B(1); var k: K := new K(1); var d: D := new D(1);\n  %s\n  return 0;\n}\n' "$2" > "$T/m.lyx"
  rm -f "$T/m"
  ( cd "$T" && "$LYXC" --std-path="$ROOT" -I . m.lyx -o m ) >"$T/log" 2>&1
  if [ "$3" = still ]; then [ -x "$T/m" ] && ok "$1" || nok "$1: $(grep -a -m2 error "$T/log")"
  else grep -aq 'sema error (line 7): Wert liegt ausserhalb' "$T/log" && ok "$1" || nok "$1: nicht gemeldet"; fi
}
for z in "freie Funktion|var a: int64 := F(%s);|100|101" "Konstruktor|var e: B := new B(%s);|100|101" \
         "Methode|b.M(%s);|1|0" "geerbter Konstruktor|var e: K := new K(%s);|100|101" \
         "geerbte Methode importiert|k.M(%s);|100|500" "Konstruktor lokal|var e: C := new C(%s);|10|11" \
         "geerbter Konstruktor lokal|var e: D := new D(%s);|10|11" "geerbte Methode lokal|d.G(%s);|10|11"; do
  IFS='|' read -r n r gut schlecht <<< "$z"
  pruefe "$n $schlecht meldet" "$(printf "$r" "$schlecht")" melden
  pruefe "$n $gut still"       "$(printf "$r" "$gut")" still
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
