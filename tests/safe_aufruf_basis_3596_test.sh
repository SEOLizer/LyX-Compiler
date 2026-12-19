#!/usr/bin/env bash
# tests/safe_aufruf_basis_3596_test.sh — #3596: `?.` mit Methodenaufruf verlangt
# links einen Lesepfad ohne Nebenwirkung (Name, Feldkette, Element a[i]). Ein
# Aufruf links wird vom Codegen zweimal ausgewertet, also MUSS er laut abgewiesen
# werden (rc != 0 mit Meldung), nicht still doppelt laufen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

printf 'unit main;\ntype K = class { n: int64; fn z(): int64 { return self.n; } };\nfn f(): K { return new K(); }\nfn main(): int64 { PrintInt(f()?.z() ?? -1); return 0; }\n' > "$TMP/call.lyx"
out="$(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/call.lyx" -o "$TMP/call.bin" 2>&1)"; rc=$?
if [ $rc != 0 ] && grep -q "verlangt links eine Variable" <<<"$out"; then ok "Aufruf links von ?. wird laut abgewiesen"
else no "Aufruf links von ?. (rc=$rc)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
