#!/usr/bin/env bash
# tests/fdc_zeitbericht_3781_test.sh -- #3781, B06: Iterationen, lokaler und
# transitiver Stack, Ausfuehrungszeit und Reaktionsfrist sind getrennte
# Pflichten; eine eingehaltene Iterationsgrenze belegt keine Mikrosekunden.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null || { echo "HINWEIS: python3 fehlt, Zeitbericht nicht geprueft"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1
baue() { local q="$1" z="$2"; shift 2; "$LYXC" --std-path="$ROOT" "$q" -o "$z" "$@" > "$z.log" 2>&1; }
# feld <bericht> <id> -> STATUS|art|wert|grenze|einheit|offen|verhalten
feld() {
  python3 -I -c 'import json,sys
for p in json.load(open(sys.argv[1]))["obligations"]:
    if p["id"]==sys.argv[2]: print("|".join(str(p.get(k)) for k in ("status","evidence_kind","value","limit","limit_unit","open","behaviour")))' "$1" "$2"
}
pruefe() { local s; s="$(feld "$2" "$3")"; case "$s" in $4) ok;; *) no "$1" "erwartet $4, ist $s";; esac; }

cat > s.lyx <<'LYX'
@wcet(1)
fn hilf(a: u32): u32 { var b: u32 := a + 1; return b; }
@wcet(20)
fn summe(n: u32): u32 {
  var s: u32 := 0;
  for i := 0 to 9 do { s := s + hilf(n); }
  return s;
}
fn main(): int64 { return summe(1) as int64; }
LYX
printf 'model zeit version 1\nsymbol s.summe\ninput n: u32 [0 .. 9]\nstack rahmen local 4096 B\ntime lauf exec 50 us\ntime antwort reaction 200 us measured 7 source "perf-lauf-1"\n' > s.fdc
baue s.lyx s --fdc-model s.fdc --evidence-report s.json || no "Bau" "$(tail -3 s.log)"
pruefe "Iterationen eingehalten" s.json s.summe/wcet 'PASS|STATIC_BOUND|*|20|iterations|*|*weder Zeit*'
pruefe "B06 Mikrosekunden offen" s.json s.summe/fdc_exec_time_lauf 'UNPROVEN|*|None|50|us|*Zielmodell*|*'
pruefe "nur gemessen" s.json s.summe/fdc_reaction_deadline_antwort 'UNPROVEN|MEASURED|7|200|us|*perf-lauf-1*|*'
# Gegenprobe: ohne time-Anweisung keine Zeitpflicht
printf 'model zeit version 1\nsymbol s.summe\ninput n: u32 [0 .. 9]\nensures result >= 0\n' > o.fdc
baue s.lyx o --fdc-model o.fdc --evidence-report o.json && ! grep -q 'fdc_exec_time\|fdc_reaction_deadline\|fdc_stack_local' o.json && ok || no "ohne time" "$(tail -3 o.log)"
printf 'model zeit version 1\nsymbol s.summe\ninput n: u32 [0 .. 9]\ntime lauf exec 50 ms\n' > m.fdc
! baue s.lyx m --fdc-model m.fdc && grep -q 'LYX-FDC-003' m.log && ok || no "fremde Einheit" "$(tail -3 m.log)"

# ── Stack: lokal und transitiv getrennt; unbekannte Tiefe bleibt offen ───────
cat > k.lyx <<'LYX'
fn blatt(a: int64): int64 { var x: int64 := a * 3; return x; }
@stack_limit(4096)
@performance(max_stack: 4096)
fn kette(a: int64): int64 { return blatt(a) + 1; }
fn main(): int64 { return kette(1); }
LYX
baue k.lyx k --evidence-report k.json || no "Bau k" "$(tail -3 k.log)"
pruefe "lokaler Stack" s.json s.summe/fdc_stack_local_rahmen 'PASS|EXACT_ARTIFACT|*|4096|B|*|lokaler Stack*'
sed 's/local 4096 B/local 8 B/' s.fdc > e.fdc; baue s.lyx e --fdc-model e.fdc --evidence-report e.json
pruefe "Rahmen zu gross" e.json s.summe/fdc_stack_local_rahmen 'FAIL|EXACT_ARTIFACT|*|8|B|*'
pruefe "transitiver Stack" k.json k.kette/max_stack 'PASS|STATIC_BOUND|*|4096|B|*|*transitiver Stack*'
# Diagnose folgt dem Urteil am Erzeugnis, auch ohne Bericht.
baue s.lyx e --fdc-model e.fdc && grep -q 'LYX-FDC-007: s.summe/fdc_stack_local_rahmen: Rahmen .* ueber der Grenze 8 B' e.log && ok || no "Stack-Meldung" "$(grep FDC e.log | head -3)"
sed '/^time/d' s.fdc > g.fdc; baue s.lyx g --fdc-model g.fdc && ! grep -q 'LYX-FDC-007: s.summe/fdc_stack' g.log && ok || no "keine Meldung bei PASS" "$(grep FDC g.log | head -3)"
python3 -I "$ROOT/tools/evidence_check.py" e.json e > p.log 2>&1 && ok || no "Pruefer stack" "$(head -3 p.log)"
python3 -I "$ROOT/tools/evidence_check.py" s.json s > p.log 2>&1 && ok || no "Pruefer time" "$(head -3 p.log)"
# Erklaerter Interrupt: die Tiefe ist unbekannt und bleibt offen.
printf 'fn gross(a: u32): u32 { return a + 1; }\nfn isr() { }\nfn main(): int64 { return gross(1) as int64; }\n' > i.lyx
printf 'model i version 1\nsymbol i.gross\ninput a: u32 [0 .. 9]\ninterrupt isr\nstack r local 4096 B\n' > i.fdc
baue i.lyx i --fdc-model i.fdc --evidence-report i.json || no "Bau i" "$(tail -3 i.log)"
pruefe "Interrupttiefe offen" i.json i.gross/fdc_interrupt_depth 'UNPROVEN|*Interrupttiefe*'
# Widerspruechliche Annahmen: der Rahmen passt, trotzdem kein PASS.
sed 's/^stack/assume n > 5 owner "x" source "y"\nassume n < 3 owner "x" source "y"\n&/' s.fdc > w.fdc; baue s.lyx w --fdc-model w.fdc --evidence-report w.json
pruefe "gesperrtes Modell: Stack" w.json s.summe/fdc_stack_local_rahmen 'UNPROVEN|*Modell gesperrt*'


cat > r.lyx <<'LYX'
@performance(max_stack: 4096)
fn tief(a: int64): int64 { if (a <= 0) { return 0; } return 1 + tief(a - 1); }
fn main(): int64 { return tief(3); }
LYX
rm -f r.json
baue r.lyx r --evidence-report r.json
if [ -f r.json ]; then pruefe "Rekursion offen" r.json r.tief/max_stack 'UNPROVEN|*'
else grep -q 'UNPROVEN\|LYX-PERF' r.log && ! grep -q 'max_stack Wert.*PASS' r.log && ok || no "Rekursion offen" "$(tail -3 r.log)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
