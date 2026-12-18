#!/usr/bin/env bash
# tests/formatstring_lyu_3478_test.sh -- #3478: die @formatstring-Marke ueberlebt
# die .lyu. Vorher uebersetzte ein falsches Format gegen eine .lyu mit rc 0.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1
cat > fmod.lyx <<'E'
pub fn Log(a: int64, @formatstring fmt: pchar, x: int64): int64 { return a + x; }
pub fn Roh(a: int64, fmt: pchar, x: int64): int64 { return a + x; }
pub fn Fest(@formatstring con fmt: pchar, x: int64): int64 { return x; }
pub type Protok = class {
  n: int64;
  fn Schreib(a: int64, @formatstring fmt: pchar, x: int64): int64 { return a + x; }
};
E
"$LYXC" --compile-unit fmod.lyx -o fmod.lyu --target=arm64 --std-path="$ROOT" > log 2>&1 || { echo "FAIL .lyu-Bau: $(tail -3 log)"; exit 1; }
mv fmod.lyx fmod.quelle   # nur noch die .lyu
baue() { printf 'import fmod;\nfn main(): int64 { %s return 0; }\n' "$1" > p.lyx; "$LYXC" p.lyx --target=arm64 --std-path="$ROOT" -o p > log 2>&1; }
baue 'Log(1, "%z"c, 2);'; rc=$?
if [ $rc != 0 ] && grep -q "Log: unbekannter Spezifizierer" log; then ok "falsches Format gegen .lyu gemeldet"; else no "falsches Format" "rc=$rc $(tail -3 log)"; fi
if baue 'Log(1, "%d"c, 2);'; then ok "richtiges Format uebersetzt"; else no "richtiges Format" "$(tail -3 log)"; fi
if baue 'Roh(1, "%z"c, 2);'; then ok "Parameter ohne Marke bleibt ungeprueft"; else no "ohne Marke" "$(tail -3 log)"; fi
if baue 'Fest("%d"c, 2);'; then ok "@formatstring con: uebersetzt"; else no "con" "$(tail -3 log)"; fi
baue 'var p: Protok := new Protok(); p.Schreib(1, "%z"c, 2);'; rc=$?
if [ $rc != 0 ] && grep -q "Schreib: unbekannter Spezifizierer" log; then ok "Methode gegen .lyu gemeldet"; else no "Methode" "rc=$rc $(tail -3 log)"; fi
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL -eq 0 ]
