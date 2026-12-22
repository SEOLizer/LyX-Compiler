#!/usr/bin/env bash
# tests/o0_zielzweig_3868_test.sh -- #3868: `if TARGET_OS == ...` faellt auch bei -O0.
#   Vorher: bei -O0 erreichte der INAKTIVE LyxOS-Zweig in std/thread.lyx die
#   Linux-Pruefung cg_futexArity und brach die Uebersetzung ab.
#   Beide Seiten: der tote Zweig wird nicht geprueft, der AKTIVE schon.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/th.lyx" <<'LYX'
import std.thread;
fn main(): int64 {
  return Futex2Requeue(0, 0, 0, 0, 1, 1);
}
LYX
# toter LyxOS-Zweig mit LyxOS-Stelligkeit (2 Argumente): darf auf Linux nicht pruefen
cat > "$TMP/tot.lyx" <<'LYX'
fn main(): int64 {
  var f: int64 := mmap(0, 4096, 3, 34, -1, 0);
  var r: int64 := 0;
  if TARGET_OS == OS_LYXOS { r := sys_futex_wake(f, 1); } else { r := 7; }
  return r - 7;
}
LYX
# AKTIVER Linux-Zweig mit falscher Stelligkeit: muss abgelehnt werden
cat > "$TMP/aktiv.lyx" <<'LYX'
fn main(): int64 {
  var f: int64 := mmap(0, 4096, 3, 34, -1, 0);
  var r: int64 := 0;
  if TARGET_OS != OS_LYXOS { r := sys_futex_wake(f, 1); }
  return r;
}
LYX
for o in -O0 -O2; do
  if ( cd "$TMP" && "$LYXC" --std-path="$ROOT" $o th.lyx -o th_$o ) >"$TMP/th.log" 2>&1; then ok "std.thread $o uebersetzt"
  else nok "std.thread $o: $(grep -v '^warning' "$TMP/th.log" | tail -2)"; fi
  if ( cd "$TMP" && "$LYXC" --std-path="$ROOT" $o tot.lyx -o tot_$o ) >"$TMP/tot.log" 2>&1; then
    ( ulimit -v 4000000; "$TMP/tot_$o" ); rc=$?
    if [ "$rc" -eq 0 ]; then ok "toter LyxOS-Zweig $o: Linux-Zweig lief (rc 0)"; else nok "toter Zweig $o: rc $rc statt 0"; fi
  else nok "toter LyxOS-Zweig $o uebersetzt nicht: $(grep -v '^warning' "$TMP/tot.log" | tail -2)"; fi
  if ( cd "$TMP" && "$LYXC" --std-path="$ROOT" $o aktiv.lyx -o aktiv_$o ) >"$TMP/akt.log" 2>&1; then nok "aktiver Zweig $o: falsche Stelligkeit uebersetzt"
  elif grep -q "erwartet auf Linux genau" "$TMP/akt.log"; then ok "aktiver Zweig $o abgelehnt"
  else nok "aktiver Zweig $o ohne die Meldung: $(tail -2 "$TMP/akt.log")"; fi
done
# Abnahme des Issues: dieselbe Wurzel traf std.rt, std.rt.muster und std.sysadmin
# (sys_umount: Builtin nur LyxOS, im toten LyxOS-Zweig).
for m in std.rt std.rt.muster std.sysadmin; do
  printf 'import %s;\nfn main(): int64 { return 0; }\n' "$m" > "$TMP/imp.lyx"
  if ( cd "$TMP" && "$LYXC" --std-path="$ROOT" -O0 imp.lyx -o imp_$m ) >"$TMP/imp.log" 2>&1; then ok "import $m bei -O0 uebersetzt"
  else nok "import $m bei -O0: $(grep -v '^warning' "$TMP/imp.log" | tail -2)"; fi
done
echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
