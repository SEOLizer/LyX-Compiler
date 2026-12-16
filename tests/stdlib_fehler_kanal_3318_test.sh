#!/usr/bin/env bash
# tests/stdlib_fehler_kanal_3318_test.sh -- #3318: Fehlerhelfer der stdlib schreiben auf stderr.
#
# Bis dahin schrieben 14 Fehlerhelfer (_tFail, _rgFail, _dpFail, _mkFail, _mdpFail,
# _mcFail, _bayesFail, _gaFail, _tspFail, _thFail, _tbFail, _psoFail, _mpFail,
# _metaFail) ihre Meldung per PrintStr auf STDOUT; nur _rtAbbruch lief ueber stderr.
# Gemessen wird die WIRKUNG am Erzeugnis, getrennt nach den beiden Kanaelen:
#   - jeder Fall muss rc 1 liefern (die Helfer brechen laut ab),
#   - die Meldung steht auf stderr, stdout bleibt leer,
#   - Gegenprobe: ein Programm, das ueber PrintStr druckt, hat seine Ausgabe
#     weiterhin auf stdout (der Kanal ist nicht pauschal umgelegt).
# Eine Invariante allein (kein PrintStr mehr im Rumpf) waere blind fuer die
# Wirkung -- sie laeuft nur als Ergaenzung am Ende.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAILS=0; CHECKS=0
no() { echo "FAIL $1${2:+: $2}"; FAILS=$((FAILS+1)); }
ok() { echo "PASS $1"; }

# fall NAME ERWARTET_STDERR_REGEX : Quelle auf stdin; rc 1, Meldung auf stderr, stdout leer
fall() {
  local name="$1" want="$2"
  cat > "$T/$name.lyx"
  CHECKS=$((CHECKS+1))
  if ! ( cd "$ROOT" && ulimit -v 4000000 && timeout 240 "$LYXC" --std-path="$ROOT" "$T/$name.lyx" -o "$T/$name" ) > "$T/$name.build" 2>&1; then
    no "$name: Uebersetzung" "$(head -c 300 "$T/$name.build")"; return
  fi
  ( ulimit -v 4000000; timeout 60 "$T/$name" > "$T/$name.out" 2> "$T/$name.err" ); local rc=$?
  if [ "$rc" -ne 1 ]; then no "$name" "rc=$rc, erwartet 1"; return; fi
  if grep -q -- "$want" "$T/$name.err"; then
    if [ -s "$T/$name.out" ]; then no "$name" "Meldung auf stdout: $(head -c 200 "$T/$name.out")"
    else ok "$name: rc 1, Meldung auf stderr, stdout leer"; fi
  else
    no "$name" "stderr ohne '$want': $(head -c 200 "$T/$name.err")"
  fi
}

fall bayes 'std\.bayes: BayesPosteriorMean: k < 1' <<'LYX'
import std.bayes;
fn main(): int64 {
  var x: f64 := BayesPosteriorMean(0, 0, 0);
  PrintFloat(x);
  return 0;
}
LYX

fall dp 'std\.dp: Tabelle mit Zeilenzahl <= 0' <<'LYX'
import std.dp;
fn main(): int64 {
  var t: int64 := DpTableNew(0, 1);
  return t;
}
LYX

fall markov 'std\.markov: MarkovNew: n > 4000' <<'LYX'
import std.markov;
fn main(): int64 {
  var m: int64 := MarkovNew(5000);
  return m;
}
LYX

fall meta 'std\.meta: MetaProblemNew: sz < 1' <<'LYX'
import std.alloc;
import std.meta.problem;
fn main(): int64 {
  var h: int64 := MetaProblemNew(0);
  return h;
}
LYX

# Gegenprobe: normale Ausgabe per PrintStr bleibt auf stdout, nichts auf stderr
CHECKS=$((CHECKS+1))
cat > "$T/gegen.lyx" <<'LYX'
import std.markov;
fn main(): int64 {
  var m: int64 := MarkovNew(3);
  if (m == 0) { return 1; }
  PrintStr("ok\n"c);
  return 0;
}
LYX
if ( cd "$ROOT" && ulimit -v 4000000 && timeout 240 "$LYXC" --std-path="$ROOT" "$T/gegen.lyx" -o "$T/gegen" ) > "$T/gegen.build" 2>&1; then
  ( ulimit -v 4000000; timeout 60 "$T/gegen" > "$T/gegen.out" 2> "$T/gegen.err" ); rc=$?
  if [ "$rc" -eq 0 ] && grep -qx ok "$T/gegen.out" && [ ! -s "$T/gegen.err" ]; then
    ok "Gegenprobe: PrintStr bleibt auf stdout, stderr leer"
  else
    no "Gegenprobe" "rc=$rc out=[$(head -c 100 "$T/gegen.out")] err=[$(head -c 100 "$T/gegen.err")]"
  fi
else
  no "Gegenprobe: Uebersetzung" "$(head -c 300 "$T/gegen.build")"
fi

# Ergaenzung: kein PrintStr mehr im Rumpf der Helfer (Invariante, nur Ergaenzung)
CHECKS=$((CHECKS+1))
rest=""
for f in std/test.lyx:_tFail std/regress.lyx:_rgFail std/dp.lyx:_dpFail std/markov.lyx:_mkFail \
         std/markov.lyx:_mdpFail std/mcmc.lyx:_mcFail std/bayes.lyx:_bayesFail \
         std/meta/genetic.lyx:_gaFail std/meta/tsp.lyx:_tspFail std/meta/anneal.lyx:_metaFail \
         std/meta/tsp_heur.lyx:_thFail std/meta/tabu.lyx:_tbFail std/meta/swarm.lyx:_psoFail \
         std/meta/problem.lyx:_mpFail; do
  file="$ROOT/${f%%:*}"; fn="${f##*:}"
  n=$(sed -n "/^fn $fn(msg: pchar)/,/^}/p" "$file" | grep -c '[^E]PrintStr(' || true)
  e=$(sed -n "/^fn $fn(msg: pchar)/,/^}/p" "$file" | grep -c 'EPrintStr(' || true)
  if [ "$n" != 0 ] || [ "$e" = 0 ]; then rest="$rest ${f%%:*}:$fn"; fi
done
if [ -z "$rest" ]; then ok "alle 14 Fehlerhelfer schreiben per EPrintStr"; else no "Helfer ohne stderr-Kanal" "$rest"; fi

echo "$((CHECKS-FAILS)) PASS, $FAILS FAIL"
[ "$FAILS" = 0 ]
