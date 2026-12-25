#!/usr/bin/env bash
# tests/num_pfade_3650_test.sh — #3650: num ist auf jedem nicht freigegebenen
# Ziel und mit jedem unvertraeglichen Attribut NUM005, ohne Erzeugnis.
# Programme ohne num bleiben unberuehrt.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
MAIN='fn main(): int64 { return 0; }'
F='fn d(raw: int64): f64 { var x: num := raw as num; return (x / 10) as f64; }'
A='@accuracy(abs: 0.000001)'
P='@numeric(mode: fixed, width: 32, frac: 19)'

# weist <name> <Text> <quelle> [Schalter...]
weist() {
  local name="$1" text="$2"; printf '%s\n' "$3" > "$TMP/f.lyx"; shift 3
  rm -rf "$TMP/out"; mkdir "$TMP/out"
  (cd "$TMP/out" && timeout 60 "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" -o "$TMP/out/a" "$@" > "$TMP/log" 2>&1); local rc=$?
  if [ $rc -eq 0 ] || [ $rc -ge 124 ]; then no "$name" "rc=$rc"; return; fi
  if [ -n "$(ls -A "$TMP/out")" ]; then no "$name" "Erzeugnis: $(ls "$TMP/out")"; return; fi
  grep -qF -- "$text" "$TMP/log" && ok "$name" || no "$name" "Meldung fehlt: $(head -3 "$TMP/log")"
}

Q="$A"$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"
for z in --target=arm64 --target=riscv64 --target=arm_cm --target=esp32 --target=macos-x86_64 --target=macos-arm64 \
         --target=win64 --target=lyxos --target=lyxos-kernel --target=stablehlo \
         --target=wasm32 --target=android-arm64 --target=android-x86_64 --target=windows-arm64 \
         --emit=obj --emit=lbf --shared --lint-only --mcdc --dump-ir --dump-cfg --validate-ir --provenance; do
  weist "Ziel $z" "NUM005" "$Q" "$z"
done
weist "--compile-unit" "NUM005" "unit f;"$'\n'"pub $A $P $F" --compile-unit

# Attribute: je eines, Meldung nennt es.
attr() { weist "Attribut $1" "@$1" "$2"$'\n'"$A"$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"; grep -qF NUM005 "$TMP/log" || no "Attribut $1" "kein NUM005"; }
attr wcet        '@wcet(4)'
attr stack_limit '@stack_limit(512)'
attr flight_crit '@flight_crit'
attr dal         '@dal(B)'
attr integrity   '@integrity(mode: software_lockstep)'
attr energy      '@energy(2)'
weist "Attribut energy in der Kette" "@energy" "$A"$'\n''@energy(2)'$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"
attr critical    '@critical'
weist "Attribut nach pub" "@wcet" "$A"$'\n'"$P"$'\n'"pub @wcet(4) $F"$'\n'"$MAIN"
weist "integrity der Unit" "@integrity" "@integrity(mode: software_lockstep)"$'\n'"unit f;"$'\n'"$A"$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"
weist "@redundant an num-Variable" "NUM005" "$A"$'\n'"$P"$'\n'"fn d(raw: int8): f64 { @redundant var x: num := raw as num; return x as f64; }"$'\n'"$MAIN"

# Ohne num: unberuehrt.
printf '%s\n' '@wcet(4) fn d(): int64 { return 3; }' 'fn main(): int64 { return d(); }' > "$TMP/g.lyx"
"$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -o "$TMP/g" > "$TMP/log" 2>&1 && { "$TMP/g"; [ $? -eq 3 ] && ok "ohne num" || no "ohne num" "rc"; } || no "ohne num" "$(head -3 "$TMP/log")"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
