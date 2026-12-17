#!/usr/bin/env bash
# tests/flags_wirkungslos_3340_test.sh — #3340: angenommen, aber wirkungslos.
# Bis 1.3.5H endeten `--dump-sema` und `--list` mit rc 0 ohne Ausgabe (das Feld
# wurde gesetzt und nie gelesen), und `--include` liess `...` im C-Prototyp still
# verschwinden: `int foo(int a, ...);` wurde zu `extern fn foo(a: int64): int64;`.
# Gemessen wird beides: die Ablehnung UND dass ein gewoehnlicher Prototyp weiter
# erzeugt wird.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

printf 'fn main(): int64 { return 0; }\n' > "$TMP/a.lyx"
for f in --dump-sema --list; do
  timeout 60 "$LYXC" "$TMP/a.lyx" "$f" -o "$TMP/o" >"$TMP/out" 2>&1; rc=$?
  if [ $rc -ne 0 ] && grep -q "nicht umgesetzt" "$TMP/out"; then ok "$f wird abgewiesen (rc $rc)"
  else no "$f wird abgewiesen" "rc=$rc"; fi
  if "$LYXC" --help 2>&1 | grep -q -e "^  $f "; then no "$f nicht in --help" "steht noch drin"
  else ok "$f steht nicht mehr in --help"; fi
done

printf 'int foo(int a, ...);\nint bar(int a);\n' > "$TMP/h.h"
timeout 60 "$LYXC" "$TMP/a.lyx" --include "$TMP/h.h" >"$TMP/out" 2>"$TMP/err"; rc=$?
if grep -q "^extern fn bar(a: int64): int64;" "$TMP/out"; then ok "--include: gewoehnlicher Prototyp wird erzeugt"
else no "--include: bar" "fehlt: $(cat "$TMP/out")"; fi
if grep -q "extern fn foo" "$TMP/out"; then no "--include: foo(..., ...)" "wurde mit falscher Stelligkeit gebunden"
else ok "--include: Variadik-Prototyp wird nicht mit falscher Stelligkeit erzeugt"; fi
if grep -q "'\.\.\.' ausgelassen.*foo" "$TMP/err"; then ok "--include: Auslassung wird gemeldet"
else no "--include: Meldung" "stderr: $(cat "$TMP/err")"; fi
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL -eq 0 ]
