#!/usr/bin/env bash
# tests/std_namenskollision_3263_test.sh — #3263.
#
# std.fs und std.fs_ext exportierten FileExists und FileSize unter demselben
# Namen. Wer beide importierte, bekam eine Mehrdeutigkeit, auch ohne die Namen
# zu benutzen. Dieser Test sucht solche Kollisionen ueber ALLE std-Units:
#
# Eine Probe importiert jede Unit unter std/ in EINER Uebersetzung. Der Compiler
# meldet die Mehrdeutigkeit beim Import, nicht an der Aufrufstelle, also genuegt
# ein Lauf statt paarweiser Uebersetzungen. Gemessen wird die Menge der
# gemeldeten Kollisionen (Name, Unit, Unit), nicht die Zahl der Zeilen.
#
# Der Bestand hat heute bekannte Kollisionen (tests/std_kollisionen_bekannt.txt),
# die nicht zu #3263 gehoeren. Der Test ist rot bei JEDER neuen Kollision und
# bei jeder bekannten, die verschwunden ist (dann den Eintrag streichen).

set -u
export LC_ALL=C   # sort und comm muessen dieselbe Ordnung benutzen
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
# Die Probe uebersetzt alle std-Units in EINEM Aufruf: allein 33 s (2026-12-18), im parallelen Volllauf
# mehr. Das Vorgabelimit des Guards (60 s) schnitt sie ab und der Test las die abgeschnittene
# Kollisionsliste als "bekannte Kollision verschwunden" (rot nur unter Last, einmal je Volllauf).
LYXC_VM_KB=$(( 8 * 1024 * 1024 )); LYXC_TIMEOUT=900
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
BEKANNT="$(dirname "$0")/std_kollisionen_bekannt.txt"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# Probe: jede Unit unter std/ importieren, dazu main
( cd "$ROOT/std" && find . -name '*.lyx' | sed 's|^\./||; s|\.lyx$||; s|/|.|g' | sort ) \
  | sed 's/^/import std./; s/$/;/' > "$TMP/probe.lyx"
echo 'fn main(): int64 { return 0; }' >> "$TMP/probe.lyx"
anzahl=$(grep -c '^import ' "$TMP/probe.lyx")

( cd "$ROOT" && ulimit -v 8000000; timeout 900 "$LYXC" "$TMP/probe.lyx" --std-path=. -o "$TMP/probe" ) > "$TMP/out.txt" 2>&1
rc=$?
if [ $rc -eq 124 ]; then no "Probe ($anzahl Units): Zeitueberschreitung -- Kollisionsliste unvollstaendig, kein Urteil"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; fi
if [ $rc -ge 128 ]; then no "Probe ($anzahl Units): Absturz rc=$rc"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; fi

# Gemeldete Kollisionen als "Name A B" mit A<B, sortiert und ohne Dubletten
sed -n "s/.*mehrdeutiges Symbol '\([^']*\)' -- exportiert von '\([^']*\)' und '\([^']*\)'.*/\1 \2 \3/p" "$TMP/out.txt" \
  | awk '{ if ($2 < $3) print $1, $2, $3; else print $1, $3, $2 }' | sort -u > "$TMP/ist.txt"

# Die Probe muss die Importe wirklich geprueft haben: ohne Kollisionsmeldung und
# ohne Ende-Meldung waere ein gruener Lauf wertlos.
if [ ! -s "$TMP/ist.txt" ] && ! grep -q "sema error" "$TMP/out.txt"; then
  no "Probe ($anzahl Units): der Compiler hat die Importe nicht geprueft" "$(tail -2 "$TMP/out.txt" | tr '\n' ' ')"
else
  ok "Probe ($anzahl Units): Import-Pruefung lief bis zur Kollisionsmeldung"
fi

# Bekannte Kollisionen ohne Kommentarzeilen
grep -v '^#' "$BEKANNT" | grep -v '^[[:space:]]*$' | sort -u > "$TMP/soll.txt"

neu=$(comm -13 "$TMP/soll.txt" "$TMP/ist.txt")
weg=$(comm -23 "$TMP/soll.txt" "$TMP/ist.txt")

if [ -z "$neu" ]; then ok "keine neue Namenskollision ueber alle std-Units";
else no "neue Namenskollision (nicht in $(basename "$BEKANNT"))" "$(echo "$neu" | tr '\n' ';')"; fi

if [ -z "$weg" ]; then ok "jede bekannte Kollision ist noch gemeldet (Liste aktuell)";
else no "bekannte Kollision nicht mehr gemeldet -- Eintrag streichen" "$(echo "$weg" | tr '\n' ';')"; fi

# Die Paarung fs/fs_ext ist der Anlass: sie darf nie wieder auftauchen
if grep -q "^FileExists std.fs std.fs_ext$\|^FileSize std.fs std.fs_ext$" "$TMP/ist.txt"; then
  no "std.fs und std.fs_ext kollidieren erneut (FileExists/FileSize)"
else
  ok "std.fs und std.fs_ext kollidieren nicht (FileExists, FileSize)"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
