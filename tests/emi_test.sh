#!/usr/bin/env bash
# tests/emi_test.sh — #3498: Kurzlauf der metamorphen Tests (tools/emi.sh) ueber
# tests/emi/grund.lyx mit zwei Gegenproben. Langer Lauf: make emi.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if bash "$ROOT/tools/emi.sh" "$ROOT/tests/emi/grund.lyx" > "$TMP/a" 2>&1
then ok "alle Umformungen aendern den Code und keine das Verhalten"; else no "Kurzlauf"; cat "$TMP/a"; fi
# Die eingebaute Mutation (toter Zweig laeuft doch) muss gefunden werden.
if ! EMI_MUTATION=1 EMI_UMF=totzweig bash "$ROOT/tools/emi.sh" "$ROOT/tests/emi/grund.lyx" > "$TMP/b" 2>&1 &&
   grep -q '^FAIL totzweig emi_grund' "$TMP/b"
then ok "Gegenprobe: eingebaute Mutation gefunden"; else no "Gegenprobe Mutation"; cat "$TMP/b"; fi
# Eine Umformung ohne Codeaenderung (keine Schleife im Programm) muss rot sein.
printf 'unit main;\nfn main(): int64 { PrintStr("a"); return 0; }\n' > "$TMP/leer.lyx"
printf 'a' > "$TMP/leer.expected"
if ! EMI_UMF=schleife bash "$ROOT/tools/emi.sh" "$TMP/leer.lyx" > "$TMP/c" 2>&1 &&
   grep -q '^FAIL schleife: aendert nirgends' "$TMP/c"
then ok "Gegenprobe: wirkungslose Umformung gemeldet"; else no "Gegenprobe wirkungslos"; cat "$TMP/c"; fi

# umbenennen darf das c-String-Suffix ("x"c) nicht als Variable c umbenennen.
if EMI_UMF=umbenennen bash "$ROOT/tools/emi.sh" "$ROOT/tests/differenz/args_reihenfolge.lyx" > "$TMP/d" 2>&1
then ok "umbenennen laesst \"..\"c stehen"; else no "c-Suffix"; cat "$TMP/d"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
