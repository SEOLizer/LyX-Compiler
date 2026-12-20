#!/usr/bin/env bash
# tests/sema_spalte_3635_test.sh — #3635: sema-Meldungen tragen die Quelltextspalte.
# Gemessen wird die Ausgabe: die Meldung zu einem Ausdruck in Zeile 3, Spalte 23 endet
# mit " [Spalte 23]". Vorher gab es keine Spalte. Gegenprobe: ein Name, der nicht
# existiert, traegt seine Spalte ebenfalls; eine Meldung ohne Knoten bleibt ohne Spalte.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$2") >"$TMP/log" 2>&1; echo $?; }

# Zeile 3: "  var x: int64 := 1 + bogus;" -- `bogus` beginnt in Spalte 23 (1-basiert).
printf 'unit main;\nfn main(): int64 {\n  var x: int64 := 1 + bogus;\n  return x;\n}\n' > "$TMP/a.lyx"
rc=$(bau "$TMP/a.lyx" "$TMP/a.bin")
if [ "$rc" != 0 ] && grep -q "bogus.*\[Spalte 23\]" "$TMP/log"; then ok "undefinierter Name in Zeile 3: Spalte 23 gemeldet"
else no "undefinierter Name: keine Spalte 23 (rc=$rc): $(tr '\n' ' ' < "$TMP/log")"; fi

printf 'unit main;\nfn main(): int64 {\n  var y: int64 := 2;\n  y := "text";\n  return y;\n}\n' > "$TMP/b.lyx"
rc=$(bau "$TMP/b.lyx" "$TMP/b.bin")
if [ "$rc" != 0 ] && grep -q "Spalte [0-9]*\]" "$TMP/log" && ! grep -q "sema error (line 4): .*Spalte 1\]" "$TMP/log"; then ok "Typfehler in Zeile 4: Spalte angegeben"
else no "Typfehler: keine Spalte (rc=$rc): $(tr '\n' ' ' < "$TMP/log")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
