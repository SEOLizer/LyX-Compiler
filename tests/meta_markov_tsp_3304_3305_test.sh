#!/usr/bin/env bash
# tests/meta_markov_tsp_3304_3305_test.sh -- Befunde aus #3304 (std.meta) und #3305
# (std.markov, std.mcmc). Gemessen werden Wirkung und Rueckgabe: Exit-Code, Meldung
# und gedruckte Werte. Erwartete Werte sind von Hand gerechnet (Kommentar je Fall).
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
  # PrintF64 schliesst mit Zeilenumbruch ab: Ausgabe zu einer Zeile zusammenziehen.
  local flat
  flat="$(tr '\n' ' ' < "$T/$name.out" | tr -s ' ' | sed 's/^ //; s/ $//')"
  if [ -n "$want_out" ] && ! printf '%s\n' "$flat" | grep >/dev/null -Ec -- "$want_out"; then
    echo "FAIL $name: Ausgabe passt nicht zu '$want_out' (war: $flat)"; FAILS=$((FAILS+1)); return
  fi
}

# ── #3305 std.markov ─────────────────────────────────────────────────────────

# Issue-Beispiel: 0 -> 1 sicher; Zustand 2 ist eine fremde geschlossene Klasse.
# Erwartet: Erstdurchgang gelingt, E = 1.
case_run markov_fp_fremde_klasse 0 '^ok=1 v=1\.000000$' <<'LYXSRC'
unit main;
import std.markov;
import std.alloc;
fn main(): int64 {
  var m: int64 = MarkovNew(3);
  MarkovSetP(m, 0, 1, 1.0); MarkovSetP(m, 1, 1, 1.0); MarkovSetP(m, 2, 2, 1.0);
  var c: int64 = alloc(8);
  var ok: bool = MarkovFirstPassage(m, 0, 1, c);
  PrintStr("ok="c); PrintInt(ok as int64); PrintStr(" v="c); PrintF64(peekf64(c)); PrintStr("\n"c);
  return 0;
}
LYXSRC

# Trefferwahrscheinlichkeit 1/2: E unendlich -> false, out unberuehrt; P = 0.5.
case_run markov_fp_unter_1 0 '^fp=0 hit=0\.500000 okh=1$' <<'LYXSRC'
unit main;
import std.markov;
import std.alloc;
fn main(): int64 {
  var m: int64 = MarkovNew(3);
  MarkovSetP(m, 0, 1, 0.5); MarkovSetP(m, 0, 2, 0.5); MarkovSetP(m, 1, 1, 1.0); MarkovSetP(m, 2, 2, 1.0);
  var tg: int64 = alloc(8); poke64(tg, 1);
  var pr: int64 = alloc(3 * 8);
  var okh: bool = MarkovHittingProb(m, tg, 1, pr);
  var c: int64 = alloc(8);
  var ok: bool = MarkovFirstPassage(m, 0, 1, c);
  PrintStr("fp="c); PrintInt(ok as int64); PrintStr(" hit="c); PrintF64(peekf64(pr)); PrintStr(" okh="c); PrintInt(okh as int64); PrintStr("\n"c);
  return 0;
}
LYXSRC

# Zweizustandskette: 0 -> 1 sicher, 1 -> 0 mit 1/2. E_0 = 1, E_1 = 2, Rueckkehr R_0 = 1 + E_1 = 3 = 1/pi_0.
case_run markov_erwartet_zwei 0 '^a=1\.000000 b=2\.000000 r0=3\.000000$' <<'LYXSRC'
unit main;
import std.markov;
import std.alloc;
fn main(): int64 {
  var m: int64 = MarkovNew(2);
  MarkovSetP(m, 0, 1, 1.0); MarkovSetP(m, 1, 0, 0.5); MarkovSetP(m, 1, 1, 0.5);
  var c: int64 = alloc(8);
  var okA: bool = MarkovFirstPassage(m, 0, 1, c);
  PrintStr("a="c); PrintF64(peekf64(c));
  var okB: bool = MarkovFirstPassage(m, 1, 0, c);
  PrintStr(" b="c); PrintF64(peekf64(c));
  var okR: bool = MarkovReturnTime(m, 0, c);
  PrintStr(" r0="c); PrintF64(peekf64(c)); PrintStr("\n"c);
  if (!okA || !okB || !okR) { PrintStr("fehlt\n"c); exit(1); }
  return 0;
}
LYXSRC

# Vierzustandskette mit fremder Klasse {3}. 0 bleibt mit 1/2, sonst geht es nach 1;
# 1 -> 2 sicher; 2 absorbierend. E_0[T_2] = 3 (h0 = 1 + h0/2 + 1/2, h1 = 1).
case_run markov_fp_fremde_klasse_3 0 '^e02=3\.000000 e12=1\.000000 rev=0$' <<'LYXSRC'
unit main;
import std.markov;
import std.alloc;
fn main(): int64 {
  var m: int64 = MarkovNew(4);
  MarkovSetP(m, 0, 0, 0.5); MarkovSetP(m, 0, 1, 0.5); MarkovSetP(m, 1, 2, 1.0);
  MarkovSetP(m, 2, 2, 1.0); MarkovSetP(m, 3, 3, 1.0);
  var c: int64 = alloc(8);
  var ok02: bool = MarkovFirstPassage(m, 0, 2, c);
  PrintStr("e02="c); PrintF64(peekf64(c));
  var ok12: bool = MarkovFirstPassage(m, 1, 2, c);
  PrintStr(" e12="c); PrintF64(peekf64(c));
  var okR: bool = MarkovFirstPassage(m, 2, 1, c);
  PrintStr(" rev="c); PrintInt(okR as int64); PrintStr("\n"c);
  if (!ok02 || !ok12) { PrintStr("fehlt\n"c); exit(1); }
  return 0;
}
LYXSRC

# Zustand 0 ist transient (nach 1 nie zurueck): Rueckkehr false, Erstdurchgang 0 -> 1 sicher.
case_run markov_transient_rueckkehr 0 '^rt=0 fp=1\.000000$' <<'LYXSRC'
unit main;
import std.markov;
import std.alloc;
fn main(): int64 {
  var m: int64 = MarkovNew(2);
  MarkovSetP(m, 0, 1, 1.0); MarkovSetP(m, 1, 1, 1.0);
  var c: int64 = alloc(8);
  var okR: bool = MarkovReturnTime(m, 0, c);
  PrintStr("rt="c); PrintInt(okR as int64);
  var okF: bool = MarkovFirstPassage(m, 0, 1, c);
  PrintStr(" fp="c); PrintF64(peekf64(c)); PrintStr("\n"c);
  if (!okF) { PrintStr("fp false\n"c); exit(1); }
  return 0;
}
LYXSRC

# Matrix mit unendlichen Eintraegen: false; der endliche Eintrag 0 -> 1 steht.
case_run markov_matrix_teilweise 0 '^mx=0 m01=1\.000000$' <<'LYXSRC'
unit main;
import std.markov;
import std.alloc;
fn main(): int64 {
  var m: int64 = MarkovNew(3);
  MarkovSetP(m, 0, 1, 1.0); MarkovSetP(m, 1, 1, 1.0); MarkovSetP(m, 2, 2, 1.0);
  var out: int64 = alloc(9 * 8);
  var ok: bool = MarkovFirstPassageMatrix(m, out);
  PrintStr("mx="c); PrintInt(ok as int64); PrintStr(" m01="c); PrintF64(peekf64(out + 8)); PrintStr("\n"c);
  return 0;
}
LYXSRC

# Zustandsindex ausserhalb: Abbruch mit Meldung (wie MarkovPeriod).
case_run markov_recurrent_bereich 1 'std\.markov: Zustand ausserhalb des Bereichs' <<'LYXSRC'
unit main;
import std.markov;
fn main(): int64 {
  var m: int64 = MarkovNew(2);
  MarkovSetP(m, 0, 1, 1.0); MarkovSetP(m, 1, 0, 1.0);
  var r: bool = MarkovIsRecurrent(m, 9);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

case_run markov_transient_bereich 1 'std\.markov: Zustand ausserhalb des Bereichs' <<'LYXSRC'
unit main;
import std.markov;
fn main(): int64 {
  var m: int64 = MarkovNew(2);
  MarkovSetP(m, 0, 1, 1.0); MarkovSetP(m, 1, 0, 1.0);
  var r: bool = MarkovIsTransient(m, -1);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

# Zu grosse Kette: laut statt stilles 0 (vorher lieferte MarkovNew 0).
case_run markov_new_zu_gross 1 'std\.markov: MarkovNew: n > 4000' <<'LYXSRC'
unit main;
import std.markov;
fn main(): int64 {
  var m: int64 = MarkovNew(4001);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

# ── #3305 std.mcmc ───────────────────────────────────────────────────────────

case_run mcmc_komponente_bereich 1 'std\.mcmc: McmcChainAt: Komponente ausserhalb' <<'LYXSRC'
unit main;
import std.mcmc;
import std.alloc;
fn LpN(x: int64, c: int64): f64 { var d: f64 = peekf64(x) - 2.0; return 0.0 - 0.5 * d * d; }
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 0.0);
  var c: int64 = McmcChainNew(1, 10);
  McmcMetropolis(LpN, x0, 1, 1.0, 5, 0, 3, 0, c);
  PrintF64(McmcChainAt(c, 0, 5));
  PrintStr("\n"c);
  return 0;
}
LYXSRC

# ── #3304 std.meta ───────────────────────────────────────────────────────────

# Problem ohne Zielfunktion: laut mit Baustein-Meldung, nicht Exit 139.
case_run meta_hc_ohne_zielfunktion 1 'std\.meta: MetaProblemCheck: Baustein fehlt' <<'LYXSRC'
unit main;
import std.alloc;
import std.meta.problem;
import std.meta.local;
fn nbI(src: int64, idx: int64, dst: int64, ctx: int64): bool { pokef64(dst, peekf64(src)); return true; }
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 5.0);
  var out: int64 = alloc(8);
  var p: int64 = MetaProblemNew(8);
  MetaProblemSetNeighbor(p, nbI);
  var f: f64 = MetaHillClimbP(p, 1, nbI, x0, 10, out);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

# Unbekannter Abkuehlungsplan (7): laut.
case_run meta_anneal_plan_unbekannt 1 'std\.meta: MetaAnneal: unbekannter Abkuehlungsplan' <<'LYXSRC'
unit main;
import std.alloc;
import std.meta.anneal;
fn objN(s: int64, c: int64): f64 { return peekf64(s) * peekf64(s) - 3.0 * peekf64(s); }
fn nbA(src: int64, dst: int64, ctx: int64): void { pokef64(dst, peekf64(src) + 0.5); }
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 5.0);
  var out: int64 = alloc(8);
  var a: f64 = MetaAnneal(8, x0, objN, nbA, 0, 2.0, 0.9, 7, 300, 42, out);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

# Gegenprobe: Plan 1 (LINEAR) laeuft und findet das Minimum x = 1.5 (Wert -2.25)
# von Start 5.0 (Wert 10.0) aus; gemessen -2.249994 bei Seed 42.
case_run meta_anneal_plan_linear_gegenprobe 0 '^ok$' <<'LYXSRC'
unit main;
import std.alloc;
import std.prob;
import std.meta.anneal;
fn objN(s: int64, c: int64): f64 { return peekf64(s) * peekf64(s) - 3.0 * peekf64(s); }
fn nbA(src: int64, dst: int64, ctx: int64): void { pokef64(dst, peekf64(src) + (ProbRandUniform() - 0.5) * 2.0); }
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 5.0);
  var out: int64 = alloc(8);
  var a: f64 = MetaAnneal(8, x0, objN, nbA, 0, 2.0, 0.9, 1, 300, 42, out);
  if (a < -2.2) { PrintStr("ok\n"c); }
  return 0;
}
LYXSRC

# Tabu ohne erlaubten Zug: Status LOCAL (0), nicht BUDGET (1).
TABU_HDR='unit main;
import std.alloc;
import std.meta.problem;
import std.meta.tabu;
import std.meta.tsp;
fn objN(s: int64, c: int64): f64 { return peekf64(s); }
fn nbI(src: int64, idx: int64, dst: int64, ctx: int64): bool { pokef64(dst, peekf64(src)); return true; }
fn rndZ(s: int64, c: int64): bool { pokef64(s, 0.0); return true; }
fn cpZ(src: int64, dst: int64, c: int64): void { pokef64(dst, peekf64(src)); }
fn mkP(): int64 {
  var p: int64 = MetaProblemNew(8);
  MetaProblemSetObjective(p, objN); MetaProblemSetNeighbor(p, nbI);
  MetaProblemSetRandom(p, rndZ); MetaProblemSetCopy(p, cpZ);
  return p;
}'

case_run meta_tabu_status_local 0 '^status=0$' <<LYXSRC
$TABU_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 5.0);
  var out: int64 = alloc(8);
  var p: int64 = mkP();
  var t: int64 = MetaTabuNew(p, 10, 10);
  MetaTabuSetNeighborhood(t, 1, nbI, 0);
  var f: f64 = MetaTabuRun(t, x0, 5, out);
  PrintStr("status="c); PrintInt(MetaProblemStatus(p)); PrintStr("\n"c);
  return 0;
}
LYXSRC

case_run meta_tabu_status_budget 0 '^status=1$' <<LYXSRC
$TABU_HDR
fn main(): int64 {
  var x0: int64 = alloc(8); pokef64(x0, 5.0);
  var out: int64 = alloc(8);
  var p: int64 = mkP();
  var t: int64 = MetaTabuNew(p, 10, 10);
  MetaTabuSetNeighborhood(t, 1, nbI, 0);
  var f: f64 = MetaTabuRun(t, x0, 1, out);
  PrintStr("status="c); PrintInt(MetaProblemStatus(p)); PrintStr("\n"c);
  return 0;
}
LYXSRC

# Zugschluessel = Staedtepaar, unabhaengig von der Position. Gleiche Staedte 3 und 6:
# in A (Identitaet) Positionen 3,6 -> IdxOf(8,3,6); in B (Rotation um 3) Positionen 0,3.
# Erwartet kA = kB = 3*8+6 = 30; die Gegenprobe Staedte 0,3 in A gibt 3.
TSP_HDR='unit main;
import std.alloc;
import std.meta.problem;
import std.meta.tabu;
import std.meta.tsp;
fn IdxOf(n: int64, i: int64, j: int64): int64 {
  var s: int64 := 0;
  var r: int64 := 0;
  while (r < i) { s := s + (n - 1 - r); r := r + 1; }
  return s + (j - i - 1);
}'

case_run meta_tsp_zugschluessel_stadt 0 '^kA=30 kB=30 kC=3$' <<LYXSRC
$TSP_HDR
fn main(): int64 {
  var d: int64 = alloc(64 * 8);
  var q: int64 := 0;
  while (q < 64) { pokef64(d + q * 8, 1.0); q := q + 1; }
  var h: int64 = TspFromMatrix(d, 8);
  var a: int64 = alloc(8 * 8);
  var b: int64 = alloc(8 * 8);
  var k: int64 := 0;
  while (k < 8) { poke64(a + k * 8, k); poke64(b + k * 8, (k + 3) % 8); k := k + 1; }
  var kA: int64 = TspMoveKey(a, IdxOf(8, 3, 6), h);
  var kB: int64 = TspMoveKey(b, IdxOf(8, 0, 3), h);
  var kC: int64 = TspMoveKey(a, IdxOf(8, 0, 3), h);
  PrintStr("kA="c); PrintInt(kA); PrintStr(" kB="c); PrintInt(kB); PrintStr(" kC="c); PrintInt(kC); PrintStr("\n"c);
  return 0;
}
LYXSRC

# Rueckzug nach einem Zug ist gesperrt: genau ein Zug steht in der Liste, und
# derselbe Zug auf der neuen Tour hat denselben Schluessel.
case_run meta_tabu_rueckzug_gesperrt 0 '^gesperrt=1 anzahl=1$' <<LYXSRC
$TSP_HDR
fn main(): int64 {
  var d: int64 = alloc(64 * 8);
  var q: int64 := 0;
  while (q < 64) { pokef64(d + q * 8, ((q * 7 + 3) % 11) as f64); q := q + 1; }
  var h: int64 = TspFromMatrix(d, 8);
  var p: int64 = TspAsProblem(h);
  var t: int64 = MetaTabuNew(p, 7, 8);
  MetaTabuSetNeighborhood(t, TspMoveCount(h), TspMoveApply, h);
  MetaTabuSetMoveKey(t, TspMoveKey, h);
  var start: int64 = alloc(8 * 8);
  var out: int64 = alloc(8 * 8);
  var k: int64 := 0;
  while (k < 8) { poke64(start + k * 8, k); k := k + 1; }
  var f: f64 = MetaTabuRun(t, start, 1, out);
  var anzahl: int64 := 0;
  var zug: int64 := -1;
  var idx: int64 := 0;
  while (idx < TspMoveCount(h)) {
    if (MetaTabuIsTabu(t, TspMoveKey(start, idx, h))) { anzahl := anzahl + 1; zug := idx; }
    idx := idx + 1;
  }
  var t2: int64 = alloc(8 * 8);
  var okT: bool = TspMoveApply(start, zug, t2, h);
  var gesperrt: bool = MetaTabuIsTabu(t, TspMoveKey(t2, zug, h));
  PrintStr("gesperrt="c); PrintInt(gesperrt as int64); PrintStr(" anzahl="c); PrintInt(anzahl); PrintStr("\n"c);
  return 0;
}
LYXSRC

case_run meta_tsp_zugschluessel_bereich 1 'TspMoveKey: idx ausserhalb' <<LYXSRC
$TSP_HDR
fn main(): int64 {
  var d: int64 = alloc(64 * 8);
  var q: int64 := 0;
  while (q < 64) { pokef64(d + q * 8, 1.0); q := q + 1; }
  var h: int64 = TspFromMatrix(d, 8);
  var a: int64 = alloc(8 * 8);
  var k: int64 := 0;
  while (k < 8) { poke64(a + k * 8, k); k := k + 1; }
  var key: int64 = TspMoveKey(a, 28, h);
  PrintStr("nicht erreicht\n");
  return 0;
}
LYXSRC

echo "Pruefungen: $CHECKS, Fehlschlaege: $FAILS"
if [ "$FAILS" -eq 0 ]; then echo PASS; else echo "FAIL $FAILS von $CHECKS"; exit 1; fi
