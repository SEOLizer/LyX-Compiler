#!/usr/bin/env bash
# tests/cdc_pfad_verschachtelt_3686_test.sh -- #3686: ein path:, das unter einem anderen desselben
# Rechts liegt, ist wirkungslos; strict weist ab, audit meldet FAIL.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $(grep -a 'error\|CDC' "$TMP/$1.o" | head -3)"; FAIL=1; }
bau() { local n="$1" p="$2" c="$3"; rm -f "$TMP/$n"
  printf 'import std.fs;\n@capabilities([%s])\nfn main(): int64 { var b: int64 := alloc(64); ReadFile("/etc/hostname"c, b as pchar, 63); return 0; }\n' "$c" > "$TMP/$n.lyx"
  (cd "$TMP" && timeout 120 "$LYXC" "$n.lyx" --std-path="$ROOT" --capability-profile="$p" -o "$n" > "$n.o" 2>&1); }
schlecht() { if bau "$1" strict "$2" || [ -e "$TMP/$1" ] || ! grep -aqF 'error: CDC005: fs.read: path:' "$TMP/$1.o"; then nok "$1"; else ok "$1"; fi; }
gut() { if bau "$1" strict "$2" && grep -aq 'CDC-Ergebnis: PASS' "$TMP/$1.o"; then ok "$1"; else nok "$1"; fi; }

schlecht unter      'fs.read(path: "/etc"), fs.read(path: "/etc/ssl")'
schlecht wurzel     'fs.read(path: "/etc/ssl"), fs.read(path: "/")'
schlecht schraegstr 'fs.read(path: "/etc/"), fs.read(path: "/etc/ssl")'
gut nebeneinander   'fs.read(path: "/etc"), fs.read(path: "/usr")'
gut praefix_nur     'fs.read(path: "/etc"), fs.read(path: "/etc2")'
gut gleich          'fs.read(path: "/etc"), fs.read(path: "/etc/")'
gut andere_rechte   'fs.read(path: "/etc"), fs.write(path: "/etc/ssl")'
if bau audit audit 'fs.read(path: "/etc"), fs.read(path: "/etc/ssl")' && grep -aqF 'audit: CDC005' "$TMP/audit.o" \
   && grep -aq 'CDC-Ergebnis: FAIL' "$TMP/audit.o"; then ok audit; else nok audit; fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
