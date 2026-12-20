#!/usr/bin/env bash
# tests/arena_abbruch_3625_test.sh — #3625: die Arena (src/std/alloc.lyx) meldet
# Speichermangel und bricht mit gesetztem AllocAbbruchBeiMangel() AUCH auf den
# Zielen ab, die kein EPrint/exit haben (i386, arm32, wasm32, arm64 ...).
#
# Ziele: x86-64, i386, arm32, arm64 (qemu), win64 (wine).
# Gemessen wird die Wirkung am Erzeugnis: Ausgabe (Meldung), Rueckgabe und Exit-Code.
#   mit AllocAbbruchBeiMangel:  Meldung mit Groesse, rc != 0 (laut), keine Ausgabe danach
#   ohne:                       Meldung, Ausgabe 0, rc 0 (Fehlerwert, Aufrufer prueft)
# Vor dem Fix schwieg das Erzeugnis auf i386/arm32 (Ausgabe "0", rc 0) — der Test war rot.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/abbruch.lyx" <<'LYX'
import src.std.alloc as ar;

fn main(): int64 {
  ar.AllocAbbruchBeiMangel();
  var p: int64 := ar.alloc(2147483648);
  PrintLn(p);
  return 0;
}
LYX
cat > "$TMP/ohne.lyx" <<'LYX'
import src.std.alloc as ar;

fn main(): int64 {
  var p: int64 := ar.alloc(2147483648);
  PrintLn(p);
  return 0;
}
LYX

# ziel emulator -> setzt $GEB (Erzeugnis)
probe() { # ziel emu name
  local z="$1" emu="$2" n="$3" tf=""
  case "$z" in x86) tf="--target=x86_64";; *) tf="--target=$z";; esac
  if ! "$LYXC" --std-path="$ROOT" $tf "$TMP/$n.lyx" -o "$TMP/$n.$z" >"$TMP/$n.$z.log" 2>&1; then
    echo "  Bau $n $z: $(grep -m1 -i error "$TMP/$n.$z.log")"; return 1
  fi
  GEB="$TMP/$n.$z"; EMU="$emu"
}
lauf() { # ziel emu name -> setzt AUS, RC
  probe "$1" "$2" "$3" || return 1
  AUS="$(timeout 60 ${EMU:+$EMU} "$GEB" 2>"$TMP/err.txt")"; RC=$?
  ERR="$(cat "$TMP/err.txt")"
}

for ziel in x86 i386 arm32 arm64 win64; do
  case "$ziel" in
    x86)   emu="";;
    i386)  emu="$(command -v qemu-i386 || true)";;
    arm32) emu="$(command -v qemu-arm || true)";;
    arm64) emu="$QEMU_ARM64";;
    win64) emu="$(command -v wine || true)";;
  esac
  [ "$ziel" = x86 ] || [ -n "$emu" ] || { echo "HINWEIS: kein Emulator fuer $ziel, uebersprungen"; continue; }
  if [ "$ziel" = x86 ]; then tgt=x86; else tgt="$ziel"; fi

  # mit Abbruch: Meldung, rc != 0
  if lauf "$tgt" "$emu" abbruch; then
    if [ "$RC" -ne 0 ] && grep -q "Anforderung 2147483648 Byte ueber der Grenze" <<<"$AUS$ERR"; then
      ok "$ziel: Abbruch mit Meldung (rc=$RC)"
    else nok "$ziel: Abbruch still oder falsch (rc=$RC, Ausgabe: $AUS, Fehler: $ERR)"; fi
  else nok "$ziel: Abbruch-Probe baut nicht"; fi

  # ohne Abbruch: Meldung, Rueckgabe 0, rc 0
  if lauf "$tgt" "$emu" ohne; then
    if [ "$RC" -eq 0 ] && grep -q "Anforderung 2147483648 Byte ueber der Grenze" <<<"$AUS$ERR" && [ "$(tail -1 <<<"$AUS")" = 0 ]; then
      ok "$ziel: ohne Abbruch Meldung, Rueckgabe 0 (rc=0)"
    else nok "$ziel: ohne Abbruch falsch (rc=$RC, Ausgabe: $AUS, Fehler: $ERR)"; fi
  else nok "$ziel: Gegenprobe baut nicht"; fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
