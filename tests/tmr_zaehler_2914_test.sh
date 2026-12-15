#!/usr/bin/env bash
# tests/tmr_zaehler_2914_test.sh -- TMR-Ereigniszaehler (#2914).
# Der Voter zaehlt jede 2:1-Heilung in tmr_korrigiert_zaehler (std.safety), nur
# im Heilzweig, saettigt bei int64-Maximum. Geprueft wird die WIRKUNG am Lauf:
# der Zaehlerwert nach echten Verfaelschungen, nicht das Vorhandensein der Datei.
# Dieselben Faelle fuer eine lokale und eine globale @redundant-Variable.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME lokal|global ERWARTET BODY -- ERWARTET: Ausgabe, Zeilen mit Leerzeichen
lauf() {
  local dekl="" lokal="  @redundant var k: int64 := 11;"
  if [ "$2" = global ]; then dekl="@redundant var k: int64 := 11;"; lokal=""; fi
  # Abstand der Kopien: lokal 8/16 im Rahmen, global CG_TMR_STRIDE (#2916) 4096/8192
  local kb=8 kc=16
  if [ "$2" = global ]; then kb=4096; kc=8192; fi
  local body="${4//KB/$kb}"; body="${body//KC/$kc}"
  printf 'import src.std.io;\nimport std.safety;\n%s\nfn main(): int64 {\n%s\n  var p: int64 := @k;\n  %s\n  return 0;\n}\n' \
    "$dekl" "$lokal" "$body" > "$TMP/c.lyx"
  rm -f "$TMP/c"
  if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c") >"$TMP/c.log" 2>&1; then
    no "$1" "uebersetzt nicht: $(grep -i error "$TMP/c.log" | head -1)"; return
  fi
  out="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?
  got="$(echo "$out" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "rc=$rc got='$got' want='$3'"; fi
}

for art in lokal global; do
  # gesund: Lesen zaehlt nichts
  lauf "${art}_gesund" $art "0 11 0" \
    'PrintLn(tmr_korrigiert()); PrintLn(k); PrintLn(tmr_korrigiert());'
  # Kopie B verfaelscht: genau eine Heilung; zweites Lesen heilt nichts mehr
  lauf "${art}_b_eine_heilung" $art "0 11 1 11 1" \
    'PrintLn(tmr_korrigiert()); poke64(p + KB, 5); PrintLn(k); PrintLn(tmr_korrigiert()); PrintLn(k); PrintLn(tmr_korrigiert());'
  # C verfaelscht (A==B), dann A verfaelscht (B==C): zwei Heilungen
  lauf "${art}_zwei_heilungen" $art "11 1 11 2" \
    'poke64(p + KC, 7); PrintLn(k); PrintLn(tmr_korrigiert()); poke64(p, 9); PrintLn(k); PrintLn(tmr_korrigiert());'
  # Saettigung: bei MAX-1 zwei Heilungen -- MAX, dann MAX stehen (kein Wrap-around)
  lauf "${art}_saettigung" $art "11 9223372036854775807 11 9223372036854775807" \
    'poke64(@tmr_korrigiert_zaehler, 9223372036854775806); poke64(p + KB, 5); PrintLn(k); PrintLn(tmr_korrigiert()); poke64(p + KB, 6); PrintLn(k); PrintLn(tmr_korrigiert());'
done

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
