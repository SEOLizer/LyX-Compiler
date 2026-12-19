#!/usr/bin/env bash
# tests/ansicht_push_aufruf_3582_test.sh — #3582: ein Aufruf, der (auch ueber eine
# Zwischenfunktion) ein Array per push/append vergroessert, darf nicht ein Array
# bekommen, auf das in dieser Funktion noch eine Ansicht lebt. Laut abgewiesen
# mit der Meldung des direkten push (#3526). Gegenprobe: der Aufruf VOR der Ansicht
# ist erlaubt und laeuft.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$2") 2>&1; }

printf 'unit main;\nimport std.ansicht;\nfn fill(a: int64[]) { a.push(9); }\nfn weiter(b: int64[]) { fill(b); }\nfn main(): int64 {\n  var a: int64[] := [1, 2];\n  var v: Ansicht<int64> := a[0..1];\n  weiter(a);\n  PrintInt(v[0]);\n  return 0;\n}\n' > "$TMP/weg.lyx"
out="$(bau "$TMP/weg.lyx" "$TMP/weg.bin")"; rc=$?
if [ $rc != 0 ] && grep -q "push/append nach einer Ansicht" <<<"$out"; then ok "Aufruf ueber Zwischenfunktion nach der Ansicht: laut abgewiesen"
else no "Aufruf ueber Zwischenfunktion nach der Ansicht (rc=$rc)"; fi

printf 'unit main;\nimport std.ansicht;\nfn fill(a: int64[]) { a.push(9); }\nfn main(): int64 {\n  var a: int64[] := [1, 2];\n  fill(a);\n  var v: Ansicht<int64> := a[0..1];\n  PrintInt(v[0]);\n  return 0;\n}\n' > "$TMP/vorher.lyx"
if bau "$TMP/vorher.lyx" "$TMP/vorher.bin" >/dev/null && [ "$("$TMP/vorher.bin")" = "1" ]; then ok "Aufruf vor der Ansicht: erlaubt und laeuft"
else no "Aufruf vor der Ansicht: erlaubt und laeuft"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
