#!/usr/bin/env bash
# tests/performance_3730_test.sh -- #3730: @performance wird gelesen, typisiert
# geprueft und, solange kein Paket den Schluessel durchsetzt, laut abgewiesen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { printf '%s\n' "$1" > "$TMP/c.lyx"; rm -f "$TMP/c"; "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" ${2:-} > "$TMP/log" 2>&1; }
MAIN='fn main(): int64 { return f(); }'

# weist <name> <attribut> <erwarteter Text> : Fehler mit Zeile 2, kein Erzeugnis
weist() {
  lauf $'// Zeile 1\n'"$2"$'\nfn f(): int64 { return 0; }\n'"$MAIN"
  if [ $? != 0 ] && [ ! -f "$TMP/c" ] && grep -F -- "$3" "$TMP/log" | grep -qE 'line 2|:2:'; then ok
  else no "$1" "$(grep -m2 -iE 'error' "$TMP/log")"; fi
}
P='LYX-PERF-001'
weist "unbekannter Schluessel" '@performance(max_stak: 1)'              "$P: @performance: unbekannter Schluessel"
weist "doppelter Schluessel"   '@performance(max_stack: 1, max_stack: 2)' "$P: @performance: doppelter Schluessel"
weist "negativ"                '@performance(max_stack: -1)'            "nichtnegative Ganzzahl"
weist "nicht konstant"         '@performance(max_stack: n)'             "nichtnegative Ganzzahl"
weist "2^63"                   '@performance(max_heap: 9223372036854775808)' "ueber 2^63-1"
weist "2^64 wickelt nicht auf 0" '@performance(max_heap: 0x10000000000000000)' "ueber 64 Bit"
weist "max und target"         '@performance(max_cycles: 5, target_cycles: 5, evidence: "estimate")' "schliessen sich aus"
weist "evidence unpassend"     '@performance(max_cycles: 5, evidence: "estimate")' "evidence gehoert zu target_cycles"
weist "evidence Wert"          '@performance(target_cycles: 5, evidence: "bound")' 'evidence ist "estimate" oder "measured"'
weist "target ohne evidence"   '@performance(target_cycles: 5)'         "verlangt evidence"
weist "cycles ohne Zeit"       '@performance(max_stack: 1, prefer: ["cycles"])' "cycles in prefer verlangt"
weist "doppelte Praeferenz"    '@performance(prefer: ["stack", "stack"])' "doppelte Praeferenz"
weist "unbekannte Praeferenz"  '@performance(prefer: ["speed"])'        "prefer kennt"
weist "scope Wert"             '@performance(max_stack: 1, scope: "x")' "scope ist"
weist "leer"                   '@performance()'                         "mindestens eine Grenze"
weist "zweimal am selben fn"   '@performance(max_stack: 1) @performance(max_heap: 0)' "$P: @performance steht doppelt"

# Gueltige Vertraege ohne Pruefer nennen ihr freischaltendes Paket.
# (max_stack, max_heap: 0, max_code_size und scope prueft pc_bilanz_3732_test.sh.)
gate() { # name, argumente, code, issue
  lauf "@performance($2) fn f(): int64 { return 0; }"$'\n'"$MAIN"
  if [ $? != 0 ] && [ ! -f "$TMP/c" ] && grep -F "$3" "$TMP/log" | grep -qF "($4)"; then ok
  else no "$1" "$(grep -m3 -E 'error' "$TMP/log")"; fi
}
lauf '@performance(max_heap: 80) fn f(): int64 { return 0; }'$'\n'"$MAIN"
[ $? = 0 ] && ok || no max_heapN "$(grep -m2 error "$TMP/log")"
lauf '@performance(target_cycles: 5, evidence: "estimate") fn f(): int64 { return 0; }'$'\n'"$MAIN"
[ $? = 0 ] && grep -q "TARGET_UNKNOWN" "$TMP/log" && ok || no target "$(grep -m2 -E "error|LYX" "$TMP/log")"
lauf '@performance(target_cycles: 5, evidence: "measured") fn f(): int64 { return 0; }'$'\n'"$MAIN"
[ $? = 0 ] && grep -q 'TARGET_UNKNOWN' "$TMP/log" && ok || no measured "$(grep -m2 -E 'error|LYX' "$TMP/log")"
lauf '@performance(prefer: ["stack"]) fn f(): int64 { return 0; }'$'\n'"$MAIN"
[ $? = 0 ] && ok || no prefer "$(grep -m2 error "$TMP/log")"
gate max_cycles    'max_cycles: 500'       "LYX-PERF-004: @performance an f: max_cycles UNPROVEN: keine Zyklenschranke" '#3747, #3748'

# hex_max: die groesste Grenze 2^63-1 wird angenommen und geprueft
lauf "@performance(max_stack: 0x7fffffffffffffff) fn f(): int64 { return 0; }"$'\n'"$MAIN"
[ $? = 0 ] && ok || no hex_max "$(grep -m2 error "$TMP/log")"

# Methode, geschachtelte Funktion, generische Funktion, importierte Unit
lauf 'type K = class { x: int64; @performance(target_cycles: 8, evidence: "estimate") fn m(): int64 { return 0; } };
fn main(): int64 { return 0; }'
grep -q 'K.m: TARGET_UNKNOWN' "$TMP/log" && ok || no Methode "$(grep -m2 error "$TMP/log")"
lauf 'fn main(): int64 { @performance(target_cycles: 8, evidence: "estimate") fn g(): int64 { return 0; } return g(); }'
grep -q 'main.g: TARGET_UNKNOWN' "$TMP/log" && ok || no geschachtelt "$(grep -m2 error "$TMP/log")"
lauf '@performance(target_cycles: 8, evidence: "estimate") fn id<T>(x: T): T { return x; }
fn main(): int64 { return id<int64>(0); }'
grep -q 'id: TARGET_UNKNOWN' "$TMP/log" && ok || no generisch "$(grep -m2 error "$TMP/log")"
printf 'unit u;\n@performance(target_cycles: 0, evidence: "estimate") pub fn h(): int64 { return 0; }\n' > "$TMP/u.lyx"
lauf 'import u;
fn main(): int64 { return h(); }' "-I $TMP"
grep -q 'h: TARGET_UNKNOWN' "$TMP/log" && ok || no "importierte Unit" "$(grep -m2 -E 'error|LYX' "$TMP/log")"
# ohne Rumpf
lauf 'type K = abstract class { abstract @performance(max_stack: 8) fn m(): int64; };
fn main(): int64 { return 0; }'
[ $? != 0 ] && grep -q 'verlangt eine Funktion mit Rumpf' "$TMP/log" && ok || no "abstrakt" "$(grep -m2 error "$TMP/log")"

# anderes Ziel: laut
lauf "@performance(max_heap: 0) fn f(): int64 { return 0; }"$'\n'"$MAIN" --target=arm64
[ $? != 0 ] && grep -q 'LYX-PERF-001.*Ziel nicht unterstuetzt' "$TMP/log" && ok || no "arm64" "$(grep -m2 error "$TMP/log")"

# ein Name, der wie das Attribut heisst, bleibt ein gewoehnlicher Name
lauf 'fn main(): int64 { var performance: int64 := 0; return performance; }'
[ $? = 0 ] && ok || no "Bezeichner performance" "$(grep -m2 error "$TMP/log")"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
