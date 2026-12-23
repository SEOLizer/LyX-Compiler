#!/usr/bin/env bash
# tests/debug_info_units_3242_test.sh — #3242: Zeilentabelle je Quelldatei.
#
# Bis 1.2.53A stand nur die Hauptdatei in der Zeilentabelle. Funktionen aus
# importierten Units bekamen deren Zeilennummer, aber den Dateinamen der
# Hauptdatei: Verdopple (helfer.lyx:4) hiess haupt.lyx:4, und die Deklarations-
# marke der Unit gab eine zweite Fundstelle in main.
#
# Gemessen wird die WIRKUNG am Erzeugnis, nicht das Vorhandensein:
#   1. addr2line an der Funktionsadresse (aus .debug_info) liefert Datei UND Zeile.
#   2. Die Zeilentabelle (readelf, decodedline) fuehrt helfer.lyx mit genau den
#      Zeilen 4 und 9 -- nicht mit der Zeile 4 der Hauptdatei.
#   3. gdb: Verdopple und Dreifach haben je genau EINE Fundstelle (wenn gdb da ist).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

for w in addr2line readelf; do
  command -v "$w" >/dev/null 2>&1 || { echo "FAIL $w fehlt -- NICHT gemessen"; exit 1; }
done

# low_pc einer Funktion aus .debug_info (readelf liest, nicht lyxc).
low_pc() {  # datei, name
  readelf --debug-dump=info "$1" 2>/dev/null | awk -v n="$2" '
    /DW_AT_name/ { split($0, a, ": "); nm = a[length(a)] }
    /DW_AT_low_pc/ && nm == n { print $NF; exit }'
}
# Adresse + 5 (mitten im Prolog, nicht genau am Anfang)
plus5() { printf '0x%x' $(( $1 + 5 )); }

# Repro wortlich aus #3242
cat > "$TMP/helfer.lyx" <<'LYX'
unit helfer;
import std.io;

pub fn Verdopple(x: int64): int64 {
  var y: int64 := x * 2;
  return y;
}

pub fn Dreifach(x: int64): int64 {
  var z: int64 := x * 3;
  return z;
}
LYX
cat > "$TMP/haupt.lyx" <<'LYX'
import std.io;
import helfer;

fn main(): int64 {
  var a: int64 := 21;
  var b: int64 := Verdopple(a);
  var c: int64 := Dreifach(b);
  PrintStrLn(IntToStr(c));
  return 0;
}
LYX

cd "$TMP"
if ( timeout 240 "$LYXC" --std-path="$ROOT" haupt.lyx -I . --debug --debug-symbols -o haupt ) >bl.log 2>&1 && [ -x haupt ]; then
  ok "Bau mit --debug --debug-symbols"
else
  nok "Bau: $(head -c 300 bl.log)"; echo "$PASS PASS, $FAIL FAIL"; exit 1
fi

# 1. Datei und Zeile je Funktion, an der Funktionsadresse gemessen
for f in Verdopple:helfer.lyx:4 Dreifach:helfer.lyx:9 main:haupt.lyx:4; do
  name="${f%%:*}"; soll="${f#*:}"; sollDatei="${soll%:*}"; sollZeile="${soll##*:}"
  a="$(low_pc haupt "$name")"
  if [ -z "$a" ]; then nok "$name fehlt in .debug_info"; continue; fi
  aus="$(addr2line -f -e haupt "$(plus5 "$a")" | tr '\n' '|')"
  if [ "$aus" = "$name|$sollDatei:$sollZeile|" ] || [[ "$aus" == "$name|"*"/$sollDatei:$sollZeile|" ]] || [[ "$aus" == "$name|./$sollDatei:$sollZeile|" ]]; then
    ok "addr2line $name -> $sollDatei:$sollZeile"
  else
    nok "addr2line $name -> [$aus] statt [$name|$sollDatei:$sollZeile|]"
  fi
done

# 2. Zeilentabelle: helfer.lyx mit genau den Zeilen 4 und 9
zeilen="$(readelf --debug-dump=decodedline haupt 2>/dev/null | awk '$1=="helfer.lyx" && $2 ~ /^[0-9]+$/ {print $2}' | tr '\n' ' ')"
if [ "$zeilen" = "4 9 " ]; then ok "decodedline: helfer.lyx mit Zeilen 4 9"; else nok "decodedline: helfer.lyx Zeilen [$zeilen] statt [4 9 ]"; fi

# 3. gdb: genau eine Fundstelle je Funktion
if command -v gdb >/dev/null 2>&1; then
  g="$(timeout 60 gdb -batch -nx -ex 'break Verdopple' -ex 'break Dreifach' -ex 'info breakpoints' ./haupt 2>&1)"
  if echo "$g" | grep >/dev/null -c 'in Verdopple at helfer.lyx:4' && echo "$g" | grep >/dev/null -c 'in Dreifach at helfer.lyx:9' \
     && ! echo "$g" | grep >/dev/null -cE '^[0-9]+\.[0-9]+ '; then
    ok "gdb: Verdopple/Dreifach je eine Fundstelle in helfer.lyx"
  else
    nok "gdb: $(echo "$g" | grep -E 'Haltepunkt|in (Verdopple|Dreifach)|^[0-9]+\.[0-9]+ ' | head -6 | tr '\n' ' ')"
  fi
else
  echo "HINWEIS gdb fehlt -- Fundstellen nicht gemessen (addr2line und decodedline oben)"
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
