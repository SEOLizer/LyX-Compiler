#!/usr/bin/env bash
# tests/dec_attribut_test.sh — #3702: @decision(exact) neben Schutzattributen.
# @flight_crit, @dal, @integrity, @redundant: DEC007 (der direkte Vergleich
# liefe an Voter und Integritaetspruefung vorbei). @wcet, @stack_limit und
# @energy sind frei: die Schranken gelten fuer das erzeugte Programm.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

M='  @decision(exact) if (degrees(raw) >= 20.3) { return 1; }'
U='  if (degrees(raw) >= 20.3) { return 1; }'
# mk <attribut vor degrees> <attribut vor f> <rumpfzeile>
mk() {
  printf '%s\n' 'import std.io;' 'type Raw = int64 range -1000..1000;' \
    '@accuracy(abs: 0.000001, rel: 0.0)' '@numeric(mode: precision, bits: 53)' "$1" \
    'fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }' \
    "$2" 'fn f(raw: Raw): int64 {' "$3" '  return 0;' '}' \
    'fn main(): int64 { var i: int64 := 200; while (i < 210) { PrintInt(f(i)); i := i + 1; } return 0; }' > "$TMP/p.lyx"
}
bau() { rm -f "$TMP/p"; out="$("$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" "$@" 2>&1)"; rc=$?; }
soll=0001111111
laeuft() { bau; if [ $rc -eq 0 ] && [ "$("$TMP/p")" = "$soll" ]; then ok "$1"; else no "$1" "rc=$rc $(grep -E 'error|DEC|NUM' <<<"$out" | head -3)"; fi; }
weist() { bau; if [ $rc -ne 0 ] && grep -qE "$2" <<<"$out" && [ ! -e "$TMP/p" ]; then ok "$1"; else no "$1" "rc=$rc $(grep -E 'error|DEC|NUM' <<<"$out" | head -3)"; fi; }

mk '' '' "$M"; laeuft "Kontrolle ohne Attribut"
for a in '@flight_crit' '@dal(A)' '@integrity(mode: software_lockstep)'; do
  mk '' "$a" "$M"; weist "$a an der Umgebung -> DEC007" 'DEC007'
  mk "$a" '' "$M"; weist "$a an der num-Funktion -> abgewiesen" 'DEC007|NUM005'
done

mk '' '' "  @redundant var r: Raw := raw;
  @decision(exact) if (degrees(r) >= 20.3) { return 1; }"; weist "@redundant Argument -> DEC007" 'DEC007'

mk '' '' "$M"; sed -i '1i @integrity(mode: scrubbed, interval: 100)\nunit p;' "$TMP/p.lyx"; weist "@integrity(scrubbed) an der Unit -> DEC007" 'DEC007'
# @energy an der num-Funktion bleibt NUM005. Vor der Umgebung gilt es seit
# #4135 nur fuer diese (bis dahin unit-weit und darum NUM005).
mk '@energy(1)' '' "$M"; weist "@energy(1) an der num-Funktion -> NUM005" 'NUM005'
mk '' '@energy(1)' "$M"; laeuft "@energy(1) als Attribut an der Umgebung"

# @wcet: gezaehlt wird weiter mit dem ersetzten Aufruf (obere Schranke).
mk '@wcet(100)' '@wcet(128)' "$M"; laeuft "@wcet(128) markiert"
mk '@wcet(100)' '@wcet(64)' "$M"; weist "@wcet(64) zu klein" '@wcet'
mk '' '@wcet(128)' "$M"; weist "@wcet ohne Schranke der Wertfunktion" '@wcet'

# @stack_limit: gemessen am Erzeugnis -- ohne Aufruf entfaellt dessen Rahmen.
mk '' '@stack_limit(56)' "$M"; laeuft "@stack_limit(56) markiert"
mk '' '@stack_limit(56)' "$U"; weist "@stack_limit(56) unmarkiert: Aufrufkette zu gross" 'stack_limit'
mk '' '@stack_limit(8)' "$M"; weist "@stack_limit(8) markiert: Rahmen zaehlt" 'stack_limit'

# @energy: es gibt nur die eine Fassung des Vergleichs, auf jeder Stufe richtig.
for n in 1 5; do mk '' '' "  @energy($n);
$M"; laeuft "@energy($n)"; done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
