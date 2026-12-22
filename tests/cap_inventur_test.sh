#!/usr/bin/env bash
# tests/cap_inventur_test.sh -- #3665: jede Registry-Zeile ist zugeordnet, und die
# Messung am Erzeugnis (seccomp/Landlock/CAPS) setzt UND setzt nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
export LYXC
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()   { echo "PASS $1"; PASS=$((PASS+1)); }
nein() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
W="$ROOT/tools/cap_inventur.py"

# 1. Gegenprobe: eine neue Registry-Zeile ohne Zuordnung ist ein Fehler.
mkdir -p "$TMP/b/src" "$TMP/b/tools"
cp -r "$ROOT/src/security" "$ROOT/src/tooling" "$TMP/b/src/"; cp "$ROOT/tools/cap_inventur_bekannt.txt" "$TMP/b/tools/"
if ROOT="$TMP/b" python3 -I "$W" statisch >"$TMP/o" 2>&1; then ok "unveraenderte Aufzaehlungen"; else nein "unveraenderte Aufzaehlungen: $(cat "$TMP/o")"; fi
sed -i 's/^pub con CAP_COUNT:.*/pub con CAP_PROBE: int64 := 52;\npub con CAP_COUNT: int64 := 53;/' "$TMP/b/src/security/capabilities.lyx"
if ! ROOT="$TMP/b" python3 -I "$W" statisch >"$TMP/o" 2>&1 && grep -q 'ohne-name CAP_PROBE' "$TMP/o"; then
  ok "neue Zeile ohne Zuordnung wird gemeldet"; else nein "neue Zeile nicht gemeldet: $(cat "$TMP/o")"; fi

# 2. Messung am Erzeugnis. Ohne strace ist nichts gemessen -- laut, nicht gruen.
if ! command -v strace >/dev/null 2>&1; then
  echo "SKIP Messung: strace fehlt"; echo "== cap_inventur: $PASS PASS, $FAIL FAIL (Messung NICHT gefahren)"; [ "$FAIL" = 0 ]; exit
fi
if python3 -I "$W" pruefen >"$TMP/p" 2>&1; then ok "pruefen: $(tail -1 "$TMP/p")"; else nein "pruefen: $(cat "$TMP/p")"; fi
python3 -I "$W" tabelle >"$TMP/t" 2>&1 || nein "tabelle"
zeile() { grep -F "| \`$1\` |" "$TMP/t" | head -1 | awk -F'|' -v s="$2" '{print $s}'; }
hat()   { if zeile "$1" "$2" | grep -qE -- "$3"; then ok "$1: $3"; else nein "$1 ohne $3: $(zeile "$1" "$2")"; fi; }
nicht() { if zeile "$1" "$2" | grep -qE -- "$3"; then nein "$1 darf $3 nicht setzen"; else ok "$1 ohne $3"; fi; }
# Spalten: 5 seccomp, 6 Landlock, 7 Proxy, 8 CAPS
hat   fs.read   5 'openat \[bedingt'
nicht fs.read   5 'mkdir'
hat   fs.create 5 'mkdir'
nicht fs.create 5 'unlink'
hat   fs.delete 5 'unlink'
hat   fs.read   6 'READ_FILE'
nicht fs.read   6 'WRITE_FILE'
hat   fs.read   8 '0x1 '
nicht process.exit 8 '0x8'
hat   network.tcp.connect 7 'ja'
nicht network.tcp.connect 5 'connect,'

echo "== cap_inventur: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
