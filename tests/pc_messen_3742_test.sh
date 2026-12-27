#!/usr/bin/env bash
# tests/pc_messen_3742_test.sh -- #3742: Auswertung (Rang ceil(0,99 n)),
# Messbindung an den Code-Hash, TARGET_UNKNOWN, LYX-PERF-008. Die Werte hier
# sind synthetisch; ein echter Lauf ist examples/performance/xor_mess.lyx.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
MESS="$ROOT/tools/perf_messen.sh"
baue() { local q="$1" o="$2"; shift 2; rm -f "$o"; timeout 120 "$LYXC" --std-path="$ROOT" "$q" -o "$o" "$@" > log 2>&1; }

# Werte 1..2000 in zufaelliger Folge: Rang ceil(0,99*2000)=1980
{ echo "Z core_cycles"; echo "R 5"; seq 1 2000 | sort -R | sed 's/^/S k /'; } > roh
bash "$MESS" --auswerten roh h f > erg
grep -q ' n=2000 p99=1980 median=1000 max=2000 ' erg && grep -q 'zuverlaessig=ja' erg && ok || no Rang "$(cat erg)"
{ echo "Z core_cycles"; echo "R 5"; seq 1 1001 | sed 's/^/S k /'; } > roh
bash "$MESS" --auswerten roh h f | grep -q ' p99=991 ' && ok || no "Rang 1001" "ceil(990,99)=991"
{ echo "Z core_cycles"; echo "R 100"; for i in $(seq 1000); do echo "S k 150"; done; } > roh
bash "$MESS" --auswerten roh h f | grep -q 'zuverlaessig=nein' && ok || no Rahmen "zu gross nicht gemeldet"
echo "Z fehlt" > roh
bash "$MESS" --auswerten roh h f | grep -q 'zaehler=fehlt' && ok || no Zaehler "fehlt nicht gemeldet"

printf '@performance(target_cycles: 100, evidence: "measured", max_stack: 4096)\nfn calc(n: int64): int64 { return n + 1; }\nfn main(): int64 { return calc(0) - 1; }\n' > p.lyx
baue p.lyx a --perf-auftrag=auf && grep -q 'TARGET_UNKNOWN.*keine --perf-messung' log && ok || no "ohne Messung" "$(grep LYX log)"
H="$(head -1 auf | sed 's/code=\([0-9a-f]*\).*/\1/')"
[ ${#H} = 64 ] && grep -q 'symbol=calc ziel=100' auf && ok || no Auftrag "$(cat auf)"
zeile() { echo "code=$1 symbol=calc zaehler=$2 klasse=k n=30000 p99=$3 zuverlaessig=ja"; }
{ zeile "$H" core_cycles 80; zeile "$H" core_cycles 90; } > m
baue p.lyx a --perf-messung=m --explain-performance && grep -q 'TARGET_MET.*p99 90' log && ok || no MET "$(grep LYX log)"
zeile "$H" core_cycles 190 > m
baue p.lyx a --perf-messung=m && grep -q 'TARGET_MISSED.*p99 190' log && ok || no MISSED "$(grep LYX log)"
zeile "$H" ref_cycles 10 > m
baue p.lyx a --perf-messung=m && grep -q 'TARGET_UNKNOWN.*Kerntakte' log && ok || no rdtsc "$(grep LYX log)"
zeile 0000 core_cycles 10 > m
baue p.lyx a --perf-messung=m && grep -q 'TARGET_UNKNOWN.*keine Messung' log && ok || no "fremder Code" "$(grep LYX log)"
# Messung ueber der statischen Stapelschranke sperrt den Nachweis
echo "code=$H symbol=calc stack=100000" > m
baue p.lyx b --perf-messung=m; [ $? != 0 ] && [ ! -f b ] && grep -q 'LYX-PERF-008' log && ok || no 008 "$(grep LYX log)"
# #3746: das Gegenbeispiel ist archiviert: Artefakt, Zeile (Zaehler/Eingabe), Version
grep -q "^gegenbeispiel artefakt=$H .*symbol=calc metrik=max_stack gemessen=100000 .* modell=." m.gegenbeispiel && grep -q '^code=.* stack=100000$' m.gegenbeispiel && [ "$(sha256sum "m.$H.code" | cut -d' ' -f1)" = "$H" ] && ok || no Archiv "$(cat m.gegenbeispiel 2>/dev/null)"
# Nullregel Heap: eine beobachtete Anforderung widerspricht max_heap: 0
printf '@performance(target_cycles: 100, evidence: "measured", max_heap: 0)\nfn calc(n: int64): int64 { return n + 1; }\nfn main(): int64 { return calc(0) - 1; }\n' > h.lyx
baue h.lyx h --perf-auftrag=aufh; HH="$(sed -n '1s/code=\([0-9a-f]*\).*/\1/p' aufh)"
echo "code=$HH symbol=calc stack=8 heap_anforderungen=1" > mh
baue h.lyx h2 --perf-messung=mh; [ $? != 0 ] && [ ! -f h2 ] && grep -q 'LYX-PERF-008: calc: max_heap' log && grep -q 'metrik=max_heap' mh.gegenbeispiel && ok || no "008 Heap" "$(grep LYX log)"
echo "code=$HH symbol=calc stack=8 heap_anforderungen=0" > mh0
baue h.lyx h3 --perf-messung=mh0 && [ ! -f mh0.gegenbeispiel ] && ok || no "008 Heap ohne Anforderung" "$(grep LYX log)"
# Messung erfuellt nie max_cycles
sed 's/target_cycles: 100, evidence: "measured", /max_cycles: 500, /' p.lyx > q.lyx
baue q.lyx c --perf-messung=m; [ $? != 0 ] && grep -q 'LYX-PERF-004' log && ok || no max_cycles "$(grep error log)"

# ── zurueckgehaltener Korpus ──────────────────────────────────────────────
ab() { echo "code=$H symbol=calc zaehler=core_cycles klasse=$1 n=30000 p99=$2 zuverlaessig=ja korpus=abnahme"; }
zeile "$H" core_cycles 80 > m
ab neu 84 > m2
bash "$MESS" --abnahme auf m m2 > log && grep -q '^ABNAHME PASS .*auswahl=80 abnahme=84' log && grep -q '# sha256' m2.entscheid && ok || no Abnahme "$(cat log)"
ab neu 85 > m2
bash "$MESS" --abnahme auf m m2 > log; [ $? != 0 ] && grep -q 'ueber 105' log && ok || no "Abnahme zu langsam" "$(cat log)"
ab k 80 > m2
bash "$MESS" --abnahme auf m m2 > log; [ $? != 0 ] && grep -q 'Klasse doppelt' log && ok || no "Abnahme Klasse" "$(cat log)"
: > m2
bash "$MESS" --abnahme auf m m2 > log; [ $? != 0 ] && grep -q 'keine Abnahmemessung' log && ok || no "Abnahme leer" "$(cat log)"
ab neu 10 > m2
baue p.lyx a --perf-messung=m2 && grep -q 'TARGET_UNKNOWN' log && ok || no "Abnahme waehlt nie" "$(grep LYX log)"

# ── Messauftrag beim Cross-Build ──────────────────────────────────────────
printf '@performance(target_cycles: 100, evidence: "measured")\nfn calc(n: int64): int64 { return n + 1; }\nfn main(): int64 { return calc(0) - 1; }\n' > x.lyx
for z in arm64 riscv64; do
  baue x.lyx x_$z --target=$z --perf-auftrag=auf_$z && grep -q 'TARGET_UNKNOWN' log && [ -f x_$z ] && grep -q 'symbol=calc ziel=100' auf_$z && ok || no "Auftrag $z" "$(grep -m2 -E 'LYX|rror' log)"
  echo "code=$(sed -n '1s/code=\([0-9a-f]*\).*/\1/p' auf_$z) symbol=calc zaehler=core_cycles klasse=k n=30000 p99=40 zuverlaessig=ja" > m_$z
  baue x.lyx y_$z --target=$z --perf-messung=m_$z --explain-performance && grep -q 'TARGET_MET.*p99 40' log && ok || no "Messung $z" "$(grep -m2 -E 'LYX|TARGET|rror' log)"
  baue x.lyx n_$z --target=$z; [ $? != 0 ] && grep -q 'LYX-PERF-001' log && ok || no "ohne Messung $z" "$(grep -m2 -E 'LYX|rror' log)"
done

# ── gemessener Stapel statt Handeintrag ───────────────────────────────────
if command -v gdb >/dev/null; then
  : > ms
  baue p.lyx s --map-file --perf-auftrag=aufs && bash "$ROOT/tools/perf_stapel.sh" aufs ms s && grep -q ' symbol=calc stack=[1-9][0-9]* heap_anforderungen=0 zaehler=gdb_stepi eingabe=-$' ms && ok || no Stapelwerkzeug "$(cat ms log)"
  W="$(sed -n 's/.* stack=\([0-9]*\).*/\1/p' ms)"
  baue p.lyx s2 --perf-messung=ms --explain-performance && ! grep -q 'LYX-PERF-008' log && ok || no "Stapel widerspricht nicht" "w=$W $(grep LYX log)"
  # zwei Vertraege in einem Auftrag: beide Zeilen; fremder Hash: Abbruch
  printf '@performance(target_cycles: 100, evidence: "measured")\nfn a1(n: int64): int64 { return n + 1; }\n@performance(target_cycles: 100, evidence: "measured")\nfn a2(n: int64): int64 { return n + 2; }\nfn main(): int64 { return a1(0) + a2(0) - 3; }\n' > zw.lyx
  : > mz
  baue zw.lyx zw --map-file --perf-auftrag=aufz && bash "$ROOT/tools/perf_stapel.sh" aufz mz zw && [ "$(grep -c ' stack=' mz)" = 2 ] && ok || no "zwei Vertraege" "$(cat aufz mz)"
  echo "code=0000 symbol=a1 ziel=1" >> aufz
  bash "$ROOT/tools/perf_stapel.sh" aufz mz zw > log 2>&1; [ $? != 0 ] && grep -q 'mehrere Code-Hashes' log && ok || no "zwei Hashes" "$(cat log)"
  : > mk
  STAPEL_SCHRITTE=1 bash "$ROOT/tools/perf_stapel.sh" aufs mk s > log 2>&1; [ $? != 0 ] && [ ! -s mk ] && ok || no "Schrittgrenze ohne Wert" "$(cat mk)"
else echo "HINWEIS: gdb fehlt, Stapelwerkzeug nicht gefahren"; fi
# 008 auch im Cross-Build
for z in arm64 riscv64; do
  printf '@performance(max_stack: 4096)\nfn calc(n: int64): int64 { return n + 1; }\nfn main(): int64 { return calc(0) - 1; }\n' > w.lyx
  baue w.lyx w_$z --target=$z --evidence-report=w_$z.json
  baue x.lyx h_$z --target=$z --perf-auftrag=ah_$z
  printf '@performance(target_cycles: 100, evidence: "measured", max_stack: 4096)\nfn calc(n: int64): int64 { return n + 1; }\nfn main(): int64 { return calc(0) - 1; }\n' > v.lyx
  baue v.lyx v_$z --target=$z --perf-auftrag=av_$z
  echo "code=$(sed -n '1s/code=\([0-9a-f]*\).*/\1/p' av_$z) symbol=calc stack=100000" > mv_$z
  baue v.lyx u_$z --target=$z --perf-messung=mv_$z; [ $? != 0 ] && [ ! -f u_$z ] && grep -q 'LYX-PERF-008' log && ok || no "008 $z" "$(grep -m3 -E 'LYX|rror' log)"
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
