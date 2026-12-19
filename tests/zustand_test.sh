#!/usr/bin/env bash
# tests/zustand_test.sh — zustandsbasierte Tests (#3507) ueber x86-64/arm64/riscv
# mit Gegenproben: gleiche Saat = gleiche Spur, andere Saat = andere Spur, und ein
# beim Wachstum verlorenes Element MUSS das Modell melden. Echter Compilerfehler:
# make test-zustand-mutation.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0

bash "$ROOT/tools/zustandstest.sh" || FAIL=1

spur() { # SAAT DATEI
  sed "s/@SAAT@/$1/; s/@SCHRITTE@/300/" "$ROOT/tests/zustand/zustand.lyx" > "$TMP/z.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/z.lyx" -o "$TMP/z" >/dev/null 2>&1 && (ulimit -v 4000000; timeout 60 "$TMP/z" > "$2")
}
spur 7 "$TMP/a"; spur 7 "$TMP/b"; spur 8 "$TMP/c"
if [ -s "$TMP/a" ] && cmp -s "$TMP/a" "$TMP/b" && ! cmp -s "$TMP/a" "$TMP/c"; then echo "PASS Saat bestimmt die Folge"
else echo "FAIL Saat bestimmt die Folge nicht"; FAIL=1; fi

# Gegenprobe: im ersten A-Zustand nach dem Wachstum ueber 8 das letzte Element streichen.
awk '!weg && $1=="A" && $2>8 { sub(/ [0-9]+$/, ""); weg=1 } { print }' "$TMP/a" > "$TMP/kaputt"
if python3 -I "$ROOT/tests/zustand/modell.py" "$TMP/a" 300 7 >/dev/null &&
   out="$(python3 -I "$ROOT/tests/zustand/modell.py" "$TMP/kaputt" 300 7)"; then
  echo "FAIL Gegenprobe: verlorenes Element nicht gemeldet"; FAIL=1
elif grep -q "Struktur A" <<<"${out:-}"; then echo "PASS Gegenprobe"
else echo "FAIL Gegenprobe: falsche Meldung: ${out:-}"; FAIL=1; fi
exit $FAIL
