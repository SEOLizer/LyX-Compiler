#!/usr/bin/env bash
# tests/linter_sonden_3458_test.sh — die Linter-Sonden des Skills lyx-linter-test
# (#3458) und der Sondenlaeufer selbst (#3457: falsch gruen).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
export LYXC
P="$ROOT/.claude/skills/lyx-linter-test"
RUN="$P/scripts/lintprobe.sh"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$ROOT" || exit 1

if out="$(bash "$RUN" "$P"/examples/*.lyx 2>&1)"; then ok "alle Sonden: $(printf '%s\n' "$out" | tail -1)"
else no "Sonden" "$(printf '%s\n' "$out" | grep -v '^PASS' | head -8)"; fi

# rot <name> <erwartetes Stueck der Ausgabe> <Befehl...>
rot() {
  local name="$1" want="$2" out rc; shift 2
  out="$("$@" 2>&1)"; rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q -- "$want"; then ok "$name"; else no "$name" "rc=$rc $out"; fi
}
printf 'fn main( {{{\n' > "$T/parse.lyx"
printf 'fn main(): int64 { return nichtDa; }\n' > "$T/sema.lyx"
rot parsefehler "^UNSUPPORTED" bash "$RUN" "$T/parse.lyx"
rot semafehler "^UNSUPPORTED" bash "$RUN" "$T/sema.lyx"
rot kein_compiler "kein lyxc" env LYXC=/bin/false bash "$RUN" "$P/examples/w001_neg.lyx"
rot datei_fehlt "Datei fehlt" bash "$RUN" "$T/gibtsnicht.lyx"
rot null_sonden "keine Sonde" bash "$RUN"

# KNOWN deckt nur die genannten Paare
cp "$P/examples/w010_fp_dead_code.lyx" "$T/known.lyx"
echo 'fn zz(): int64 { var q: int64 := 1; return 0; }' >> "$T/known.lyx"
rot known_zu_breit "^FAIL.*ausserhalb von KNOWN" bash "$RUN" "$T/known.lyx"
printf '// KNOWN: #1 9:W001\nfn main(): int64 { return 0; }\n' > "$T/stale.lyx"
rot known_veraltet "^STALE_KNOWN" bash "$RUN" "$T/stale.lyx"

# #3533: lintprobe vergleicht nur Zeile und Code; der Name im Text hinter `+`/`-` hier.
out="$("$LYXC" --std-path="$ROOT" --lint-only --warn-all "$P/examples/mut_litziel.lyx" 2>&1)"
for v in s t; do
  if printf '%s\n' "$out" | grep -q "W029 write into a string literal via '$v'"; then ok "W029 nennt '$v'"; else no "W029 nennt '$v'" "$out"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
