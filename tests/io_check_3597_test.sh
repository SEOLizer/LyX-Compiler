#!/usr/bin/env bash
# tests/io_check_3597_test.sh — #3597: @io_check wirkt auf arm64 und riscv64 wie auf x86-64.
#
# Wirkung am Erzeugnis, nicht am Quelltext:
#   @io_check(true):  open() auf eine fehlende Datei bricht ab -- Meldung auf
#                     der Fehlerausgabe, Status 1, kein PRINT danach.
#   @io_check(false): derselbe open() laeuft weiter; IOResult() liefert -2 (ENOENT).
#   Gegenprobe: ohne Angabe (Vorgabe aus) verhaelt es sich wie (false).
# Der x86-64-Lauf ist die Referenz; arm64 und riscv64 laufen unter qemu.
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

fall() {  # fall NAME ZUSTAND -> Quelle mit @io_check(ZUSTAND) oder ohne Angabe (ZUSTAND=)
  local name="$1" z="$2"
  {
    echo "unit main;"
    echo "fn main(): int64 {"
    [ -n "$z" ] && echo "  @io_check($z);"
    echo '  var fd: int64 := open("/nonexistent/lyx_3597_zz"c, 0, 0);'
    echo '  PrintInt(IOResult()); PrintStr(" "); PrintInt(fd); PrintStr(" ");'
    echo "  return 0;"
    echo "}"
  } > "$TMP/$name.lyx"
}

# Lauf: ziel-Kurzname, Programm -> Ausgabe nach $TMP/$name.$ziel.out, Status nach .rc
lauf() {
  local ziel="$1" name="$2" tg emu=""
  case "$ziel" in
    x86) tg="" ;;
    arm64) tg="--target=arm64"; emu="$QEMU_ARM64" ;;
    riscv) tg="--target=riscv64"; emu="$QEMU_RISCV64" ;;
  esac
  ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" $tg "$TMP/$name.lyx" -o "$TMP/$name.$ziel" ) >"$TMP/$name.$ziel.log" 2>&1 \
    || { echo "UEBERSETZUNG $ziel $name"; return 1; }
  timeout 60 $emu "$TMP/$name.$ziel" > "$TMP/$name.$ziel.out" 2>&1; echo $? > "$TMP/$name.$ziel.rc"
}

fall true true; fall false false; fall vorgabe ""
for ziel in x86 arm64 riscv; do
  for name in true false vorgabe; do lauf "$ziel" "$name" || { nok "$ziel $name: uebersetzt nicht"; }; done

  rc="$(cat "$TMP/true.$ziel.rc" 2>/dev/null)"; out="$(cat "$TMP/true.$ziel.out" 2>/dev/null)"
  if [ "$rc" = 1 ] && [ "$out" = "lyxc: I/O error (use @io_check(false) to suppress)" ]; then
    ok "$ziel: @io_check(true) bricht ab (rc 1, Meldung)"
  else nok "$ziel: @io_check(true) erwartet rc 1 und Meldung, bekam rc=$rc out='$out'"; fi

  for name in false vorgabe; do
    rc="$(cat "$TMP/$name.$ziel.rc" 2>/dev/null)"; out="$(cat "$TMP/$name.$ziel.out" 2>/dev/null)"
    if [ "$rc" = 0 ] && [ "$out" = "-2 -2 " ]; then ok "$ziel: $name laeuft weiter (IOResult -2)"
    else nok "$ziel: $name erwartet rc 0 und '-2 -2 ', bekam rc=$rc out='$out'"; fi
  done
done

echo "ERGEBNIS: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
