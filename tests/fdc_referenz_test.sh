#!/usr/bin/env bash
# tests/fdc_referenz_test.sh — #3766: FDC-Referenzmodelle (Zahlen aus Konzept
# Abschnitt 10), Testvektoren und Treiber.
set -u
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
TREIBER="$ROOT/tools/fdc_treiber.sh"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

if ! "$LYXC" "$ROOT/tools/fdc_referenz.lyx" --std-path="$ROOT" -o "$TMP/ref" > "$TMP/bau.log" 2>&1; then
  cat "$TMP/bau.log"; echo "FAIL Uebersetzung"; exit 1
fi

cat > "$TMP/soll.txt" <<'TXT'
capacity cases=2176 missing_output_check=16 wrapped_guard=680
timeout cases=288 equality=84 ge_repeated=245 latched=0
config pairs=100 malformed=4
freshness cases=2028
events traces=64 flag_loses_events=43
tmr single_bit_cases=6144 limits_demonstrated=3
release cases=480 accepted=2
TXT
"$TMP/ref" > "$TMP/ist.txt"; rc=$?
[ $rc -eq 0 ] && ok "Modelle ohne Abweichung" || no "Modelle" "rc=$rc $(grep FAIL "$TMP/ist.txt")"
if head -7 "$TMP/ist.txt" | cmp -s - "$TMP/soll.txt"; then ok "Anzahlen wie Konzept Abschnitt 10"
else no "Anzahlen" "$(cat "$TMP/ist.txt")"; fi

# Summe der Ausgabe des Python-Originals (--fixtures).
"$TMP/ref" --fixtures > "$TMP/v.jsonl"
sum="$(sha256sum < "$TMP/v.jsonl" | cut -d' ' -f1)"
[ "$sum" = 56fe0da3588434ba54263bd1dee42c37db5f150a246167d0e96eed2a54a1bbe6 ] \
  && ok "Vektoren bytegleich zum Original" || no "Vektoren" "sha256 $sum"
n=$(wc -l < "$TMP/v.jsonl")
u=$(sed 's/.*"id":"\([^"]*\)".*/\1/' "$TMP/v.jsonl" | sort -u | wc -l)
c=$(grep -c '"model":"capacity/0.1"' "$TMP/v.jsonl")
t=$(grep -c '"model":"timeout/0.1"' "$TMP/v.jsonl")
[ "$n $u $c $t" = "2464 2464 2176 288" ] && ok "2464 eindeutige IDs (2176+288)" || no "IDs" "$n $u $c $t"

# Kandidat: zweite, unabhängige Rechnung in awk, nur aus der Eingabe.
cat > "$TMP/kand.awk" <<'AWK'
function zahl(k,   s) { s = $0; sub(".*\"" k "\":", "", s); return s + 0 }
/expected/ { exit 3 }
{ id = $0; sub(".*\"id\":\"", "", id); sub("\".*", "", id) }
/"capacity\/0.1"/ {
  c = zahl("capacity"); u = zahl("used"); n = zahl("n"); a = u - n - n + 1
  o = "OK"; if (a < 1) o = "UNDERFLOW"; else if (a > c) o = "OVERFLOW"
  printf "{\"id\":\"%s\",\"result\":{\"outcome\":\"%s\",\"used_after\":%d,\"reservation_fits\":%s}}\n", id, o, (o == "OK" ? a : u), (n <= c - u ? "true" : "false")
}
/"timeout\/0.1"/ {
  e = zahl("elapsed") + 1; w = zahl("new")
  printf "{\"id\":\"%s\",\"result\":{\"alarm_ticks\":[%d]}}\n", id, (e > w ? e : w)
}
AWK
lauf() { # <name> <erwarteter rc> <kandidat...>
  local name="$1" want="$2"; shift 2
  "$TREIBER" "$TMP/v.jsonl" "$@" > "$TMP/l.log" 2>&1; local rc=$?
  [ $rc -eq "$want" ] && ok "$name (rc=$rc)" || no "$name" "rc=$rc statt $want: $(cat "$TMP/l.log")"
}
awk -f "$TMP/kand.awk" < <(sed 's/,"expected":.*$/}/' "$TMP/v.jsonl") > "$TMP/r"
lauf "richtiger Kandidat, nur Eingabe" 0 awk -f "$TMP/kand.awk"
lauf "umgekehrte Reihenfolge"          0 tac "$TMP/r"
lauf "ein Ergebnis fehlt"              2 sed 1d "$TMP/r"
lauf "ein Ergebnis doppelt"            2 sed 1p "$TMP/r"
lauf "ein Ergebnis zusaetzlich"        2 sed '1{p;s/"id":"[^"]*"/"id":"R-99"/}' "$TMP/r"
lauf "ein Ergebnis falsch"             1 sed '1s/"reservation_fits":[a-z]*/"reservation_fits":null/' "$TMP/r"
lauf "Kandidat bricht ab"              2 false

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
