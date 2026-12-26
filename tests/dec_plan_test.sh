#!/usr/bin/env bash
# tests/dec_plan_test.sh — #3692/#3693: affine Normalisierung und Gegenpruefung.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if ! "$LYXC" "$ROOT/tests/dec_plan_test.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/bau.log" 2>&1; then
  grep -iE 'error' "$TMP/bau.log" | head; echo "FAIL Uebersetzung"; exit 1
fi
if out="$("$TMP/p")"; then echo "PASS Normalisierung und Gegenpruefung"; else echo "FAIL $out"; exit 1; fi

# Bericht (--numeric-report): gueltiges JSON, der Plan steht drin (rc hier nicht geprueft).
cat > "$TMP/r.lyx" <<'LYX'
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; var d: num := 10; return (x / d) as f64; }
fn main(): int64 { var raw: Raw := 203; @decision(exact) if (degrees(raw) >= 20.300000000000001) { PrintInt(1); } return 0; }
LYX
"$LYXC" "$TMP/r.lyx" --std-path="$ROOT" -o "$TMP/r" --numeric-report 2>&1 | sed -n 's/^== decision-report: //p' > "$TMP/r.json"
if python3 -I - "$TMP/r.json" <<'PY'
import json, sys
j = json.load(open(sys.argv[1]))
assert j["schema"] == "lyx.decision/0.1" and j["function"] == "degrees" and j["mode"] == "exact"
assert j["reference"] == {"a": "1", "b": "0", "d": "10"} and j["domain"] == {"min": "-1000", "max": "1000"}
assert j["literal"] == {"source": "20.300000000000001", "numerator": "20300000000000001", "denominator": "1000000000000000"}
assert j["plan"] == {"kind": "signed_compare", "bits": 64, "op": ">=", "rhs": "204"}
assert j["value_profile"] == {"mode": "precision", "bits": 53} and j["target"] == "linux-x86_64" and j["backend"] == "direct"
for k in ["unit", "unit_identity", "span", "site", "compiler", "checker", "build_options", "artifact", "operator", "proven", "tested", "measured"]:
    assert k in j, k
assert j["runtime_fallback"] is False
PY
then echo "PASS Bericht lyx.decision/0.1"; else echo "FAIL Bericht: $(head -c 600 "$TMP/r.json")"; exit 1; fi
