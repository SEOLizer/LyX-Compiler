#!/usr/bin/env bash
# tests/profile_ir_3598_test.sh — #3598: --profile auf arm64 und riscv64 (IR-Weg).
#
# Vorher: arm64 druckte bei --profile keinen Bericht; x86-64 tat es.
# Wirkung am Erzeugnis: mit --profile erscheinen je aufgerufener Funktion eine
# Zeile "[PROFILE] <name>: 1 calls, ..." (main und work), das Programmergebnis
# bleibt 499500. Gegenprobe: OHNE --profile erscheint keine solche Zeile.
# Die Zeiteinheit unterscheidet sich (x86-64: Takte, IR-Ziele: ns); geprueft
# wird der Name und die Aufrufzahl, nicht der Zeitwert.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/p.lyx" <<'LYX'
unit main;
fn work(n: int64): int64 { var s: int64 := 0; var i: int64 := 0; while (i < n) { s := s + i; i := i + 1; } return s; }
fn main(): int64 { PrintInt(work(1000)); PrintStr(" "); return 0; }
LYX

lauf() {  # ziel kennzeichen(--profile|leer) name -> stdout nach $TMP/$name
  local ziel="$1" fl="$2" name="$3" tg="" emu=""
  case "$ziel" in
    x86) ;; arm64) tg="--target=arm64"; emu="$QEMU_ARM64" ;;
    riscv) tg="--target=riscv64"; emu="$QEMU_RISCV64" ;;
  esac
  ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" $tg $fl "$TMP/p.lyx" -o "$TMP/$name" ) >"$TMP/$name.log" 2>&1 \
    || { echo "UEBERSETZUNG $ziel $name"; return 1; }
  timeout 60 $emu "$TMP/$name" > "$TMP/$name.out" 2>&1; echo "rc=$?" >> "$TMP/$name.out"
}

# #3795: der Hilfetext nennt die Ziele, die oben und unten gemessen werden.
"$LYXC" --help 2>&1 | grep >/dev/null -c -- '--profile .*(x86-64, arm64, riscv64)$' \
  && ok "--help nennt x86-64, arm64, riscv64" || nok "--help: Zielangabe zu --profile falsch"
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=lyxos --profile "$TMP/p.lyx" -o "$TMP/l") >/dev/null 2>&1; then
  nok "lyxos nimmt --profile an -- Hilfetext nachziehen"; else ok "lyxos (nicht genannt) weist --profile ab"; fi

for ziel in x86 arm64 riscv; do
  lauf "$ziel" --profile "$ziel.prof" || { nok "$ziel: Uebersetzung mit --profile"; continue; }
  out="$(cat "$TMP/$ziel.prof.out")"
  if echo "$out" | grep >/dev/null -c '^499500 ' && echo "$out" | grep >/dev/null -c '\[PROFILE\] main: 1 calls, '; then
    ok "$ziel --profile: Bericht fuer main"; else nok "$ziel --profile: kein Bericht fuer main ($out)"; fi
  if echo "$out" | grep >/dev/null -c '\[PROFILE\] work: 1 calls, '; then ok "$ziel --profile: Bericht fuer work"
  else nok "$ziel --profile: kein Bericht fuer work ($out)"; fi
  echo "$out" | grep >/dev/null -c 'rc=0$' && ok "$ziel --profile: Ergebnis und Status unveraendert" || nok "$ziel --profile: Status nicht 0 ($out)"

  lauf "$ziel" "" "$ziel.plain" || { nok "$ziel: Uebersetzung ohne --profile"; continue; }
  if grep -q '\[PROFILE\]' "$TMP/$ziel.plain.out"; then nok "$ziel ohne --profile: Bericht erscheint trotzdem"
  else ok "$ziel ohne --profile: kein Bericht (Gegenprobe)"; fi
done

echo "ERGEBNIS: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
