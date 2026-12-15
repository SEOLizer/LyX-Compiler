#!/usr/bin/env bash
# tests/meta_bayes_exit_test.sh -- Exit-Pfade "scheitert laut" (Issues #2850/#2851).
#
# Jeder Fall ist ein eigenes Lyx-Programm; gemessen werden Exit-Code (rc) und
# Ausgabe. Ein Fall, der laut scheitern soll, muss rc=1 liefern; ein bestandener
# Fall rc=0 plus den gedruckten Wert.
#   MCMC: Auswertung ohne Diagnose -> rc 1; Gate FAIL -> rc 1; PASS -> rc 0
#   MetaProblemCheck: jeder der vier erreichbaren fehlenden Bausteine -> rc 1
#   BayesUpdate: alle Hypothesen ausgeschlossen -> rc 1
#   MCMC-HPD und Thinning ohne Diagnose -> rc 1; Gitter ohne Normierung -> rc 1
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0; CHECKS=0

# case_run NAME WANT_RC WANT_OUT_REGEX ; Quelle auf stdin
case_run() {
  local name="$1" want_rc="$2" want_out="$3"
  cat > "$T/$name.lyx"
  CHECKS=$((CHECKS+1))
  ( cd "$ROOT" && ulimit -v 4000000 && timeout 240 "$LYXC" --std-path="$ROOT" "$T/$name.lyx" -o "$T/$name" ) >"$T/$name.build" 2>&1
  if [ $? -ne 0 ]; then echo "FAIL $name: Uebersetzung"; FAILS=$((FAILS+1)); return; fi
  ( ulimit -v 4000000; timeout 60 "$T/$name" ) >"$T/$name.out" 2>&1; local rc=$?
  if [ "$rc" -ne "$want_rc" ]; then
    echo "FAIL $name: rc=$rc, erwartet $want_rc"; FAILS=$((FAILS+1)); return
  fi
  if [ -n "$want_out" ] && ! grep -Eq -- "$want_out" "$T/$name.out"; then
    echo "FAIL $name: Ausgabe passt nicht zu '$want_out'"; FAILS=$((FAILS+1)); return
  fi
}

MCMC_HDR='unit main;
import std.mcmc;
import std.alloc;
fn LpN(x: int64, c: int64): f64 { var d: f64 = peekf64(x) - 2.0; return 0.0 - 0.5 * d * d; }'

case_run mcmc_undiagnosed 1 'std.mcmc: McmcPosteriorMean' <<LYXSRC
$MCMC_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 2000);
  McmcMetropolis(LpN, x0, 1, 1.0, 2000, 100, 3, 0, c);
  PrintFloat(McmcPosteriorMean(c, 0));
  return 0;
}
LYXSRC

case_run mcmc_gate_fail 1 'nicht bestanden' <<LYXSRC
$MCMC_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 60);
  McmcMetropolis(LpN, x0, 1, 1.0, 50, 0, 3, 0, c);
  if (!McmcDiagnose(c, 100000.0, 0.0, 1.0)) { PrintStr("gate abgelehnt\n"); }
  PrintFloat(McmcPosteriorMean(c, 0));
  return 0;
}
LYXSRC

case_run mcmc_gate_pass 0 '^[-0-9.]+$' <<LYXSRC
$MCMC_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 20000);
  McmcMetropolis(LpN, x0, 1, 1.0, 20000, 1000, 3, 0, c);
  McmcDiagnose(c, 100.0, 0.05, 0.95);
  PrintFloat(McmcPosteriorMean(c, 0));
  return 0;
}
LYXSRC

case_run mcmc_hpd_undiagnosed 1 'std.mcmc: McmcHpdInterval' <<LYXSRC
$MCMC_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 2000);
  McmcMetropolis(LpN, x0, 1, 1.0, 2000, 100, 3, 0, c);
  var o: int64 = alloc(16);
  McmcHpdInterval(c, 0, 0.9, o);
  PrintFloat(peekf64(o));
  return 0;
}
LYXSRC

case_run mcmc_thin_undiagnosed 1 'nicht bestanden|nicht diagnostiziert' <<LYXSRC
$MCMC_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 2000);
  McmcMetropolis(LpN, x0, 1, 1.0, 2000, 100, 3, 0, c);
  var t: int64 = McmcChainNew(1, 400);
  McmcThin(c, 5, t);
  PrintFloat(McmcPosteriorMean(t, 0));
  return 0;
}
LYXSRC

case_run mcmc_slice_pass 0 '^[-0-9.]+$' <<LYXSRC
$MCMC_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 20000);
  McmcSliceSampler(LpN, x0, 1, 1.0, 20000, 1000, 3, 0, c);
  McmcDiagnose(c, 100.0, 0.0, 1.0);
  PrintFloat(McmcPosteriorMean(c, 0));
  return 0;
}
LYXSRC

case_run bayes_grid_ohne_normierung 1 'BayesGridMean ohne Normierung' <<'LYXSRC'
unit main;
import std.bayes;
fn LpF(x: int64, c: int64): f64 { return 0.0; }
fn main(): int64 {
  var g: int64 = BayesGridNew(0.0, 1.0, 100);
  BayesGridSetPrior(g, LpF, 0);
  PrintFloat(BayesGridMean(g));
  return 0;
}
LYXSRC

case_run bayes_grid_gleichverteilung 0 '^ok$' <<'LYXSRC'
unit main;
import std.bayes;
import std.math;
fn LpF(x: int64, c: int64): f64 { return 0.0; }
fn main(): int64 {
  var g: int64 = BayesGridNew(0.0, 1.0, 101);
  BayesGridSetPrior(g, LpF, 0);
  if (!BayesGridNormalize(g)) { return 1; }
  if (AbsF64(BayesGridMean(g) - 0.5) > 0.000000001) { return 3; }
  PrintStr("ok\n");
  return 0;
}
LYXSRC

# Vier erreichbare fehlende Bausteine; jeder wird einzeln weggelassen.
for miss in obj nb rnd cp; do
  sets=""
  [ "$miss" != obj ] && sets="$sets  MetaProblemSetObjective(h, Obj);"$'\n'
  [ "$miss" != nb ]  && sets="$sets  MetaProblemSetNeighbor(h, Nb);"$'\n'
  [ "$miss" != rnd ] && sets="$sets  MetaProblemSetRandom(h, Rnd);"$'\n'
  [ "$miss" != cp ]  && sets="$sets  MetaProblemSetCopy(h, Cp);"$'\n'
  case_run "problem_fehlt_$miss" 1 'Baustein fehlt' <<LYXSRC
unit main;
import std.meta.problem;
fn Obj(st: int64, c: int64): f64 { return 1.0; }
fn Nb(s: int64, d: int64, c: int64): bool { return true; }
fn Rnd(s: int64, c: int64): bool { return true; }
fn Cp(s: int64, d: int64, c: int64): void { }
fn main(): int64 {
  var h: int64 = MetaProblemNew(8);
$sets  MetaProblemCheck(h);
  PrintStr("ok\n");
  return 0;
}
LYXSRC
done

case_run problem_vollstaendig 0 '^ok$' <<'LYXSRC'
unit main;
import std.meta.problem;
fn Obj(st: int64, c: int64): f64 { return 1.0; }
fn Nb(s: int64, d: int64, c: int64): bool { return true; }
fn Rnd(s: int64, c: int64): bool { return true; }
fn Cp(s: int64, d: int64, c: int64): void { }
fn main(): int64 {
  var h: int64 = MetaProblemNew(8);
  MetaProblemSetObjective(h, Obj); MetaProblemSetNeighbor(h, Nb);
  MetaProblemSetRandom(h, Rnd); MetaProblemSetCopy(h, Cp);
  MetaProblemCheck(h);
  PrintStr("ok\n");
  return 0;
}
LYXSRC

case_run bayes_alles_ausgeschlossen 1 'ausgeschlossen' <<'LYXSRC'
unit main;
import std.bayes;
import std.alloc;
fn main(): int64 {
  var pr: int64 = alloc(16); var lk: int64 = alloc(16); var po: int64 = alloc(16);
  pokef64(pr, 0.5); pokef64(pr + 8, 0.5);
  pokef64(lk, 0.0); pokef64(lk + 8, 0.0);
  BayesUpdate(pr, lk, 2, po);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

echo "Pruefungen: $CHECKS, Fehlschlaege: $FAILS"
if [ "$FAILS" -eq 0 ]; then echo PASS; else echo "FAIL $FAILS von $CHECKS"; exit 1; fi
