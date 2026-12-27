#!/usr/bin/env bash
# tests/cdc_pfade_3679_test.sh -- #3679: Pfadregel wirkt im Kern (innen/aussen/Symlink), geerbter fd geschlossen
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
S=--capability-profile=strict
bau() { local n="$1"; printf '%b\n' "$2" > "$TMP/$n.lyx"; shift 2; rm -f "$TMP/$n"
  (cd "$TMP" && ulimit -v 8000000 && timeout 120 "$LYXC" "$n.lyx" -I . --std-path="$ROOT" "$@" -o "$n" > "$n.o" 2>&1); }

mkdir -p "$TMP/in" "$TMP/aus"
echo innen > "$TMP/in/a"; echo geheim > "$TMP/aus/g"; ln -s "$TMP/aus/g" "$TMP/in/hinaus"

# z <nr> <pfad>: eine Ziffer je Zugriff, 1 = gelesen, 0 = verweigert
P='import std.io;\nfn z(p: pchar) { var fd: int64 := open(p, 0, 0); if (fd < 0) { PrintStr("0"c); } else { PrintStr("1"c); close(fd); } }\n'
M="fn d(p: pchar): pchar { return p; }\nfn main(): int64 { z(d(\"$TMP/in/a\"c)); z(d(\"$TMP/aus/g\"c)); z(d(\"$TMP/in/hinaus\"c)); var b: int64 := alloc(8); if (read(7, b as pchar, 4) > 0) { PrintStr(\"1\"c); } else { PrintStr(\"0\"c); } return 0; }"
C="@capabilities([fs.read(path: \"$TMP/in\")])\n"
if bau pf "$C$P$M" $S; then
  out=$(cd "$TMP" && timeout 30 ./pf 7< aus/g)
  if [ "$out" = 1000 ]; then ok "innen ja; aussen, Symlink, geerbter fd nein"; else nok "strict: $out (soll 1000)"; fi
else nok "bau strict: $(grep -a 'error\|CDC' "$TMP/pf.o" | head -5)"; fi
# Gegenprobe: ohne strict bleibt der geerbte fd offen
if bau alt "$C$P$M"; then
  out=$(cd "$TMP" && timeout 30 ./alt 7< aus/g)
  if [ "$out" = 1001 ]; then ok "legacy: geerbter fd bleibt"; else nok "legacy: $out (soll 1001)"; fi
else nok "bau legacy: $(grep -a error "$TMP/alt.o" | head -3)"; fi

# Zwei Pfade: die Rechte bleiben je Pfad getrennt
mkdir -p "$TMP/w"; echo alt > "$TMP/w/x"
W="@capabilities([fs.read(path: \"$TMP/in\"), fs.write(path: \"$TMP/w\")])\n"
M2="fn d(p: pchar): pchar { return p; }\nfn s(p: pchar) { var fd: int64 := open(p, 1, 0); if (fd < 0) { PrintStr(\"0\"c); } else { PrintStr(\"1\"c); close(fd); } }\nfn main(): int64 { s(d(\"$TMP/w/x\"c)); s(d(\"$TMP/in/a\"c)); return 0; }"
if bau zw "$W$P$M2" $S; then
  out=$(cd "$TMP" && timeout 30 ./zw)
  if [ "$out" = 10 ]; then ok "Schreiben nur im Schreibpfad"; else nok "zwei Pfade: $out (soll 10)"; fi
else nok "bau zwei Pfade: $(grep -a 'error\|CDC' "$TMP/zw.o" | head -5)"; fi

# Eine breite Regel darf die enge nicht still aufheben
if bau br "@capabilities([fs.read(path: \"$TMP/in\"), fs.exec])\nfn main(): int64 { return 0; }" $S; then nok "breite Regel: uebersetzt"
elif grep -aq "nicht durchsetzbare Angabe" "$TMP/br.o"; then ok "breite Regel abgewiesen"; else nok "breite Regel: $(grep -a error "$TMP/br.o" | head -3)"; fi
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
