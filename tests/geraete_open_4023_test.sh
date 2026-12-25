#!/usr/bin/env bash
# tests/geraete_open_4023_test.sh -- #4023: hardware.* mit Geraetepfad gibt
# open frei, aber nur fuer den Knoten; ohne Geraetepfad bleibt open zu.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
echo inhalt > "$TMP/fremd"

# bau <name> <capability> <pfad> <flags>: rc 0 = offen, sonst errno
bau() {
  printf '@capabilities([%s, system.exit])\nfn main(): int64 { var fd: int64 := sys_open("%s"c, %s, 0); if fd >= 0 { return 0; } return 0 - fd; }\n' \
    "$2" "$3" "$4" > "$TMP/$1.lyx"
  "$LYXC" --std-path=. "$TMP/$1.lyx" -o "$TMP/$1" > "$TMP/$1.log" 2>&1 || { nok "$1 uebersetzt nicht: $(grep -i error "$TMP/$1.log" | head -1)"; return 1; }
}
lauf() { # name, erwarteter rc, programm...
  local n="$1" w="$2"; shift 2
  "$@" >/dev/null 2>&1; local rc=$?
  [ $rc = "$w" ] && ok "$n" || nok "$n: rc=$rc statt $w"
}

# 159 = SIGSYS, 13 = EACCES
bau f1 'hardware.usb' "$TMP/fremd" 0 && lauf "usb: fremde Datei lesen gesperrt" 13 "$TMP/f1"
bau f2 'hardware.i2c(bus: 1)' "$TMP/fremd" 2 && lauf "i2c: fremde Datei schreiben gesperrt" 13 "$TMP/f2"
bau f3 'hardware.usb' "$TMP/fremd" 512 && lauf "usb: O_TRUNC abgewiesen" 159 "$TMP/f3"
bau f4 'hardware.usb' "$TMP/neu" 65 && { lauf "usb: O_CREAT abgewiesen" 159 "$TMP/f4"; [ ! -e "$TMP/neu" ] && ok "keine Datei angelegt" || nok "Datei angelegt"; }
[ "$(cat "$TMP/fremd")" = inhalt ] && ok "fremde Datei unveraendert" || nok "fremde Datei veraendert"
bau bl 'hardware.block' "$TMP/fremd" 0 && { lauf "block: ohne Geraetepfad kein open" 159 "$TMP/bl"; grep -q "erlaubt open NICHT" "$TMP/bl.log" && ok "block: gemeldet" || nok "block: ohne Meldung"; }

# Der Geraeteknoten selbst: echtes USB-Geraet, sonst nachgebauter Baum.
K=""; for k in /dev/bus/usb/*/*; do [ -r "$k" ] && { K="$k"; break; }; done
if [ -n "$K" ]; then
  bau g 'hardware.usb' "$K" 0 && lauf "usb: Geraeteknoten geht ($K)" 0 "$TMP/g"
elif mkdir -p "$TMP/bus/001" && : > "$TMP/bus/001/001" && bwrap --dev-bind / / --bind "$TMP/bus" /dev/bus/usb true >/dev/null 2>&1; then   # Probe = derselbe Aufruf (CI: kein /dev/bus/usb)
  bau g 'hardware.usb' /dev/bus/usb/001/001 2 && lauf "usb: Knoten geht (nachgebaut)" 0 bwrap --dev-bind / / --bind "$TMP/bus" /dev/bus/usb "$TMP/g"
else echo "SKIP Geraeteknoten (kein USB, bwrap fehlt oder darf nicht) -- Freigabe NICHT gemessen"; fi

# Ohne Landlock: Abbruch. strace spielt den alten Kernel.
if command -v strace >/dev/null 2>&1 && [ -x "$TMP/f1" ]; then
  strace -f -o /dev/null -e inject=landlock_create_ruleset:error=ENOSYS "$TMP/f1" >"$TMP/ll" 2>&1; rc=$?
  [ $rc = 126 ] && grep -q "Landlock nicht verfuegbar" "$TMP/ll" && ok "ohne Landlock bricht der Start ab" || nok "ohne Landlock: rc=$rc $(head -1 "$TMP/ll")"
else echo "SKIP ohne-Landlock (strace fehlt)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
