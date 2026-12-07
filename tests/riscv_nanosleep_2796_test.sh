#!/usr/bin/env bash
# tests/riscv_nanosleep_2796_test.sh — #2796: Builtin-Id 233 (nanosleep) fehlte
# im riscv64-Backend -- UND im arm64-Linux-Zweig.
#
# Das Issue nannte nur riscv und fuehrte den arm64-Zweig als Vorbild an.
# Gemessen auf develop war arm64 aber ebenfalls rot:
#
#     arm64: error: arm64: Builtin-ID 233 wird im Linux-Zweig nicht behandelt
#     riscv: error: riscv: Builtin-ID 233 wird nicht behandelt
#
# Eine riscv-only-Fassung hat tests/backend_abdeckung_test.sh zu Recht
# abgewiesen ("1 ID(s) kann riscv, der arm64-LINUX-Zweig nicht: [233]") -- die
# beiden Backends muessen uebereinstimmen. Geprueft werden deshalb BEIDE.
#
# `ir_lower` setzt `nanosleep(ts, rem)` und `sys_nanosleep` auf Id 233.
# Behandelt wurde sie von codegen_x86 und emit_lyxos; src/backend/riscv_linux.lyx
# kannte sie nicht und meldete "Builtin-ID 233 wird nicht behandelt".
#
# GEWICHT, gemessen an allen tests/*.lyx fuer --target=riscv:
#
#     vorher   72 von 275 uebersetzen nicht, davon 21 allein an Id 233
#     nachher  51 von 275, davon 0 an Id 233
#
# `sleep` ist in der stdlib verbreitet -- die Id blockierte also ein Zehntel
# aller Testprogramme auf diesem Ziel.
#
# WIE HIER GEMESSEN WIRD: an der DAUER, nicht am Uebersetzen. Ein `ecall` mit
# falscher Nummer, oder ein Zweig, der gar nichts emittiert, laesst das
# Programm uebersetzen und sofort zurueckkehren -- ein Test, der nur "baut" oder
# "laeuft" prueft, waere dafuer blind. Genau diese Forderung steht im Issue.
#
# Verglichen wird RELATIV gegen dasselbe Programm ohne den Schlaf. Eine feste
# Schranke waere auf einem belasteten Laeufer unsicher, weil der Start von qemu
# dort selbst Zeit braucht; beide Laeufe verschieben sich aber gemeinsam.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }

# 0,4 s — lang genug, um sich vom Start von qemu zu trennen (gemessen 15 ms),
# kurz genug, um den Lauf nicht zu dehnen.
cat > "$TMP/mit.lyx" <<'LYX'
import std.alloc;
fn main(): int64 {
  var ts: int64 := alloc(16);
  poke64(ts, 0);
  poke64(ts + 8, 400000000);
  nanosleep(ts, 0);
  return 7;
}
LYX
# Dasselbe Programm OHNE den Schlaf: derselbe Aufbau, dieselbe Allokation,
# dieselben poke64 -- nur der eine Aufruf fehlt. Damit misst die Differenz den
# SCHLAF und nicht den Rest.
cat > "$TMP/ohne.lyx" <<'LYX'
import std.alloc;
fn main(): int64 {
  var ts: int64 := alloc(16);
  poke64(ts, 0);
  poke64(ts + 8, 400000000);
  return 7;
}
LYX

pruefe_ziel() {   # ziel, emulator
  local ziel="$1" emu="$2"
  if [ -z "$emu" ]; then
    no "qemu fuer $ziel fehlt" "ohne Ausfuehrung ist die DAUER nicht messbar"
    return
  fi
  local v
  for v in mit ohne; do
    if ! ( cd "$TMP" && timeout 600 "$LYXC" --std-path="$ROOT" --target="$ziel" \
             "$v.lyx" -o "${v}_$ziel" ) > "$TMP/${v}_$ziel.log" 2>&1; then
      no "$ziel: $v uebersetzt" "$(grep -im1 -E 'error' "$TMP/${v}_$ziel.log" | cut -c1-90)"
      return
    fi
  done
  ok "$ziel: ein Programm mit nanosleep uebersetzt (vorher: Builtin-ID 233)"

  local lm lo ms_m ms_o rc_m rc_o
  lm="$(dauer "mit_$ziel" "$emu")";  ms_m="${lm%% *}";  rc_m="${lm##* }"
  lo="$(dauer "ohne_$ziel" "$emu")"; ms_o="${lo%% *}"; rc_o="${lo##* }"
  if [ "$ms_m" = "-1" ] || [ "$ms_o" = "-1" ]; then
    no "$ziel: ein Lauf endet nicht mit 7" "mit rc=$rc_m, ohne rc=$rc_o"
    return
  fi
  local d=$(( ms_m - ms_o ))
  if [ "$d" -ge 250 ]; then
    ok "$ziel: der Aufruf SCHLAEFT wirklich ($d ms mehr als ohne ihn)"
  else
    no "$ziel: kein Schlaf messbar" "nur $d ms Unterschied (mit $ms_m, ohne $ms_o) — die Nummer trifft nichts oder der Zweig emittiert nichts"
  fi
  if [ "$ms_o" -lt 250 ]; then
    ok "$ziel: Gegenprobe — ohne den Aufruf unter 250 ms ($ms_o ms)"
  else
    no "$ziel: Gegenprobe" "auch ohne Schlaf $ms_o ms — die Differenz traegt hier nicht"
  fi
}

dauer() {   # Programm, Emulator -> "ms rc", ms = -1 bei falschem rc
  local prog="$1" emu="$2" a b rc
  a="$(date +%s%N)"
  ( cd "$TMP" && ulimit -v 6000000; timeout 120 "$emu" "./$prog" )
  rc=$?
  b="$(date +%s%N)"
  rm -f "$TMP"/qemu_*.core
  if [ "$rc" -ne 7 ]; then echo "-1 $rc"; return; fi
  echo "$(( (b - a) / 1000000 )) $rc"
}

pruefe_ziel riscv "${QEMU_RISCV64:-}"
pruefe_ziel arm64 "${QEMU_ARM64:-}"

# Und die Zuordnung selbst: dieselbe generische Nummer wie im arm64-Zweig.
# Eine geratene Nummer waere der Fehler, den der lseek/truncate-Zweig darueber
# ausdruecklich vermeidet.
if grep -qE "id == 233" "$ROOT/src/backend/arm64/emit_arm64.lyx"; then
  if grep -A20 "id == 233" "$ROOT/src/backend/arm64/emit_arm64.lyx" | grep -qE "ARM64_X8, 101"; then
    ok "der arm64-Zweig nutzt die generische Nummer 101"
  else
    no "Nummer arm64" "der 233-Zweig setzt x8 nicht auf 101"
  fi
else
  no "Zweig arm64" "src/backend/arm64/emit_arm64.lyx kennt id == 233 nicht"
fi
if grep -qE "id == 233" "$ROOT/src/backend/riscv_linux.lyx"; then
  # -A30, nicht -A14: der Kommentar am Zweig ist laenger als die Emission.
  if grep -A30 "id == 233" "$ROOT/src/backend/riscv_linux.lyx" | grep -qE "RV_A7, 101"; then
    ok "der Zweig nutzt die generische Nummer 101 (wie arm64)"
  else
    no "Nummer" "der 233-Zweig setzt a7 nicht auf 101"
  fi
else
  no "Zweig" "src/backend/riscv_linux.lyx kennt id == 233 nicht"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: nanosleep uebersetzt und schlaeft auf riscv64 (#2796)"
