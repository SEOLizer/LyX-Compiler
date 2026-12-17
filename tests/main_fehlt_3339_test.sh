#!/usr/bin/env bash
# tests/main_fehlt_3339_test.sh — #3339: ein Programm ohne `main` wird auf
# JEDEM Ziel abgewiesen (Meldung "undefined function 'main'", rc 1).
# Bis 1.3.5H lieferten arm64 und macos-arm64 ein "erfolgreiches" Binary, das
# fest 42 zurueckgab (MOVZ x0,#42), bzw. liessen die erste Funktion als
# Programm laufen. Gemessen wird beides: die Ablehnung UND dass ein Programm
# mit main weiter uebersetzt (beide Seiten).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

printf 'con X: int64 := 1;\n' > "$TMP/nurcon.lyx"
printf 'fn foo(): int64 { return 7; }\n' > "$TMP/nurfoo.lyx"
printf 'fn foo(): int64 { return 7; }\nfn main(): int64 { return foo(); }\n' > "$TMP/mitmain.lyx"

for t in x86_64 arm64 macos-arm64; do
  for f in nurcon nurfoo; do
    rm -f "$TMP/o"
    timeout 100 "$LYXC" "$TMP/$f.lyx" --target=$t -o "$TMP/o" >"$TMP/log" 2>&1; rc=$?
    if [ $rc -eq 1 ] && grep -q "undefined function 'main'" "$TMP/log" && [ ! -s "$TMP/o" ]; then
      ok "$t/$f: rc 1 + Meldung + kein Erzeugnis"
    else
      no "$t/$f" "rc=$rc, Meldung: $(grep -c "undefined function 'main'" "$TMP/log"), Erzeugnis: $(stat -c %s "$TMP/o" 2>/dev/null)"
    fi
  done
  timeout 100 "$LYXC" "$TMP/mitmain.lyx" --target=$t -o "$TMP/o" >"$TMP/log" 2>&1; rc=$?
  if [ $rc -eq 0 ] && [ -s "$TMP/o" ]; then ok "$t/mitmain: uebersetzt"; else no "$t/mitmain" "rc=$rc"; fi
done

# Wirkung auf arm64 unter qemu: main (nicht die erste Funktion) liefert den Wert.
. "$(dirname "$0")/lib/qemu.sh" 2>/dev/null
if [ -n "$QEMU_ARM64" ]; then
  printf 'fn foo(): int64 { return 7; }\nfn main(): int64 { return 5; }\n' > "$TMP/zwei.lyx"
  timeout 100 "$LYXC" "$TMP/zwei.lyx" --target=arm64 -o "$TMP/z" >/dev/null 2>&1
  "$QEMU_ARM64" "$TMP/z"; r=$?
  [ $r -eq 5 ] && ok "arm64: main vor foo, rc 5" || no "arm64 lauf" "rc=$r"
fi
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL -eq 0 ]
