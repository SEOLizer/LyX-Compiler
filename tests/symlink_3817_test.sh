#!/usr/bin/env bash
# tests/symlink_3817_test.sh -- #3817: std.fs.Symlink unter @capabilities.
# Vorher starb jedes Programm mit SIGSYS (kein Name erlaubte symlink, rc 159),
# und sys_symlink hatte auf x86-64 gar keinen Codegen. Gemessen wird die WIRKUNG
# (der Link entsteht und zeigt auf das Ziel) UND die Gegenseite:
#   * ohne fs.create bleibt symlink verboten (SIGSYS, kein Link)
#   * fs.create(path:) gilt auch fuer Verweise: ausserhalb des Pfads kein Link
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
mkdir -p "$TMP/in" "$TMP/out"
mk() { # name, caps, body
  cat > "$TMP/$1.lyx" <<LYX
import std.fs;
@capabilities([$2, system.exit])
fn main(): int64 {
$3
  return 0;
}
LYX
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1 || { nok "$1 uebersetzt nicht"; grep -i error "$TMP/$1.log"; }
}
mk std 'fs.read, fs.create' "  if Symlink(\"/etc/hostname\"c, \"$TMP/out/a.lnk\"c) { PrintStr(\"JA\n\"c); } else { PrintStr(\"NEIN\n\"c); }"
mk sys 'fs.read, fs.create' "  PrintInt(sys_symlink(\"/etc/hostname\"c, 0 - 100, \"$TMP/out/b.lnk\"c)); PrintStr(\"\n\"c);"
mk ohne 'fs.read' "  if Symlink(\"/etc/hostname\"c, \"$TMP/out/c.lnk\"c) { PrintStr(\"JA\n\"c); } else { PrintStr(\"NEIN\n\"c); }"
mk pfad_drin 'fs.create(path: "'"$TMP/in"'")' "  if Symlink(\"/etc/hostname\"c, \"$TMP/in/d.lnk\"c) { PrintStr(\"JA\n\"c); } else { PrintStr(\"NEIN\n\"c); }"
mk pfad_aus 'fs.create(path: "'"$TMP/in"'")' "  if Symlink(\"/etc/hostname\"c, \"$TMP/out/e.lnk\"c) { PrintStr(\"JA\n\"c); } else { PrintStr(\"NEIN\n\"c); }"
O=$("$TMP/std" 2>&1); [ "$O" = JA ] && [ "$(readlink "$TMP/out/a.lnk")" = /etc/hostname ] && ok "Symlink legt den Link an, Ziel stimmt" || nok "Symlink ($O)"
O=$("$TMP/sys" 2>&1); [ "$O" = 0 ] && [ "$(readlink "$TMP/out/b.lnk")" = /etc/hostname ] && ok "sys_symlink (symlinkat) legt den Link an" || nok "sys_symlink ($O)"
"$TMP/ohne" >"$TMP/o" 2>&1; rc=$?; [ $rc = 159 ] && [ ! -e "$TMP/out/c.lnk" ] && ok "ohne fs.create: SIGSYS, kein Link" || nok "ohne fs.create (rc=$rc)"
O=$("$TMP/pfad_drin" 2>&1); [ "$O" = JA ] && [ -L "$TMP/in/d.lnk" ] && ok "fs.create(path:) erlaubt den Link im Pfad" || nok "pfad_drin ($O)"
O=$("$TMP/pfad_aus" 2>&1); [ "$O" = NEIN ] && [ ! -e "$TMP/out/e.lnk" ] && [ ! -L "$TMP/out/e.lnk" ] && ok "fs.create(path:) verbietet den Link ausserhalb" || nok "pfad_aus ($O)"
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL = 0 ]
