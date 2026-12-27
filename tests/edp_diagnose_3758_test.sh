#!/usr/bin/env bash
# tests/edp_diagnose_3758_test.sh -- #3758: @verified("profil") und
# --explain-contract (LYX-EVID-003/004).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { printf '%b\n' "$1" > c.lyx; shift; rm -f c ev.json; timeout 60 "$LYXC" --std-path="$ROOT" -I "$TMP" c.lyx -o c "$@" > log 2>&1; }
kurz() { grep -m4 -iE 'EVID|PERF|rror' log; }
hat() { if grep -qF -- "$2" log; then ok; else no "$1" "$(kurz)"; fi; }
M='fn main(): int64 { return f(0); }'
V='@verified("lyx.effekte@1")'

# ── ohne benanntes Profil ist @verified ein Fehler ────────────────────────
for s in '@verified' '@verified()' '@verified("x@9")' '@verified("lyx.effekte@1", 2)' '@verified(1)'; do
  lauf "$s\nfn f(a: int64): int64 { return a; }\n$M"
  if [ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-EVID-003' log; then ok; else no "abgewiesen: $s" "$(kurz)"; fi
done

# ── Bericht nennt Profil und jede ausgeloeste Verpflichtung ───────────────
lauf "$V\nfn f(a: int64): int64 { return a; }\ntype C = class { $V fn m(a: int64): int64 { return a; } };\n$M" --evidence-report ev.json || no "Bau" "$(kurz)"
if python3 -I -c 'import json
o={p["id"]:p for p in json.load(open("ev.json"))["obligations"]}
for s in ("c.f","c.C.m"):
    v=o[s+"/verified"]
    assert v["domain"]=="lyx.effekte@1: %s/no_heap, %s/no_network"%(s,s), v
    assert v["status"]=="UNPROVEN" and v["enforcement"]=="information", v
    for k in ("/no_heap","/no_network"):
        assert o[s+k]["status"]=="PASS", o[s+k]
' 2>err; then ok; else no "Sammelauftrag im Bericht" "$(tail -2 err)"; fi

# Unit: die Vertraege gelten auch importiert
printf 'unit u;\n%s\npub fn w(a: int64): int64 { return a; }\n' "$V" > u.lyx
lauf 'import u;\nfn main(): int64 { return w(0); }' --evidence-report ev.json
grep -qF '"id": "u.w/no_heap"' ev.json 2>/dev/null && grep -qF 'lyx.effekte@1: u.w/no_heap' ev.json && ok || no "importierte Unit" "$(kurz)"

# Verletzung sperrt wie bei den Einzelattributen; doppelte Nennung ist eins
H="import std.alloc;\n$V @no_heap\nfn f(a: int64): int64 { if (a < 0) { var p: int64 := alloc(8); return p; } return a; }\n$M"
lauf "$H" --explain-contract f
[ $? != 0 ] && [ ! -e c ] && ok || no "Verletzung baut nicht" "$(kurz)"
hat "Verletzung: Code der Familie" "LYX-PERF-002: f: @no_heap verletzt"
hat "Erklaerung: Kennung" "LYX-EVID-004  c.f/no_heap"
hat "Erklaerung: Status" "Status: FAIL"
hat "Erklaerung: Pfad" "Aufrufpfad: f -> alloc"
hat "Erklaerung: Abhilfe" "Abhilfe: den Aufruf im genannten Pfad entfernen"

# unbewiesen: Grund nennt die offene Stelle
lauf "@cap(system.exit)\nextern fn fremd(x: int64): int64 link \"libc.so.6\";\n@no_heap fn f(a: int64): int64 { return fremd(a); }\n$M" --explain-contract=c.f
hat "extern: Grund" "extern-Aufruf (FFI) 'fremd'"
hat "extern: Status" "Status: UNPROVEN"

# Schaetzungen/Untergrenzen erscheinen nie als garantierte Grenze
lauf "@stack_limit(4096) @wcet(100) fn f(a: int64): int64 { return a; }\n$M" --explain-contract f || no "Bau stack" "$(kurz)"
hat "stack_limit offen" "LYX-EVID-004  c.f/stack_limit"
hat "stack_limit: Zahl nur gefordert" "gefordert: 4096 B"
# im Block der stack_limit-Verpflichtung steht kein belegter Wert
z="$(sed -n '/c.f\/stack_limit/,/^[^ ]/p' log | grep -E 'belegter Wert|Nachweis:|PASS')"
[ -z "$z" ] && ok || no "stack_limit ohne Zusage" "$z"
lauf "@stack_limit(4096) @flight_crit fn f(a: int64): int64 { return a; }\n$M" --explain-contract f
hat "zwei offene ohne Minimalitaet" "Gemeinsam offen (nicht als minimale Konfliktmenge nachgewiesen): stack_limit, flight_crit"
lauf "@stack_limit(4096) @performance(max_stack: 4096) fn f(a: int64): int64 { return a; }\n$M" --explain-contract f
hat "belegter Wert nur bei PASS" "belegter Wert"
lauf "@performance(target_cycles: 100, evidence: \"estimate\") fn f(a: int64): int64 { return a; }\n$M" --explain-contract f
hat "Schaetzziel: nur gefordert" "gefordert: 100 core_cycles/call"
if grep -q 'belegter Wert' log; then no "Schaetzziel als Grenze" "$(grep -m2 Wert log)"; else ok; fi

# unbekannter Name und fehlender Name sind Fehler
lauf "$V\nfn f(a: int64): int64 { return a; }\n$M" --explain-contract gibtsnicht
[ $? != 0 ] && grep -q 'kein Vertrag an gibtsnicht' log && ok || no "unbekannt" "$(kurz)"
lauf "$M" --explain-contract
[ $? != 0 ] && grep -q 'braucht einen Namen' log && ok || no "ohne Namen" "$(kurz)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
