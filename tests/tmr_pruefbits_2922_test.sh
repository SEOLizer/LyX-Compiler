#!/usr/bin/env bash
# tests/tmr_pruefbits_2922_test.sh -- TMR-Pruefbits (#2922): CRC-8 (Polynom 0x07) je Kopie,
# Schalter --tmr-pruefbits. Geprueft wird die WIRKUNG am Lauf:
#   - 2:1 wird wie bisher geheilt (mit und ohne Schalter);
#   - 1/1/1 mit einer Kopie, deren CRC stimmt, heilt MIT Schalter zu deren Wert;
#   - 1/1/1 ohne gueltige Kopie bricht ab (wie #2912);
#   - ohne Schalter bricht 1/1/1 weiter ab (der Schalter ist der Unterschied);
#   - die CRC-Bytes entsprechen der Referenz (CRC-8 von 11 = 173).
# Dieselben Faelle lokal und global. Der Schalter ist Standard aus.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME lokal|global SCHALTER(ja|nein) ERWARTET_RC ERWARTET_AUSGABE BODY
# BODY: Schritte; KB/KC werden durch den Kopienabstand ersetzt, CRC-Adressen durch K1/K2/K3.
lauf() {
  local dekl="" lokal="  @redundant var k: int64 := 11;"
  local kb=8 kc=16 cA=-24
  if [ "$2" = global ]; then dekl="@redundant var k: int64 := 11;"; lokal=""; kb=4096; kc=8192; cA=8; fi
  local body="${6//KB/$kb}"; body="${body//KC/$kc}"
  printf 'import src.std.io;\n%s\nfn main(): int64 {\n%s\n  var p: int64 := @k;\n  %s\n  return 0;\n}\n' \
    "$dekl" "$lokal" "$body" > "$TMP/c.lyx"
  local flag=""; [ "$3" = ja ] && flag="--tmr-pruefbits"
  rm -f "$TMP/c"
  if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=linux $flag "$TMP/c.lyx" -o "$TMP/c") >"$TMP/c.log" 2>&1; then
    no "$1" "uebersetzt nicht: $(grep -i error "$TMP/c.log" | head -1)"; return
  fi
  out="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?
  got="$(echo "$out" | tr '\n' ' ')"
  if [ "$rc" = "$4" ] && [ "$got" = "$5" ]; then ok "$1"; else no "$1" "rc=$rc got='$got' want rc=$4 '$5'"; fi
}

for art in lokal global; do
  if [ "$art" = lokal ]; then CA=p-8; else CA=p+8; fi
  # gesund
  lauf "${art}_gesund" $art ja 0 "11 " 'PrintLn(k);'
  # 2:1 mit und ohne Schalter
  lauf "${art}_21_mit" $art ja 0 "11 11 " 'poke64(p + KB, 5); PrintLn(k); PrintLn(k);'
  lauf "${art}_21_ohne" $art nein 0 "11 11 " 'poke64(p + KB, 5); PrintLn(k); PrintLn(k);'
  # 1/1/1 mit gueltiger Kopie C: mit Schalter heilt, ohne Schalter Abbruch
  lauf "${art}_111_valC_mit" $art ja 0 "11 " 'poke64(p, 5); poke64(p + KB, 6); PrintLn(k);'
  lauf "${art}_111_valC_ohne" $art nein 1 "lyxc: TMR ohne Mehrheit, alle drei Kopien verschieden " 'poke64(p, 5); poke64(p + KB, 6); PrintLn(k);'
  # 1/1/1 mit gueltiger Kopie A (nur die Kopie an der Adresse)
  lauf "${art}_111_valA_mit" $art ja 0 "11 " 'poke64(p + KB, 5); poke64(p + KC, 6); PrintLn(k);'
  # 1/1/1 ohne gueltige Kopie: Abbruch auch mit Schalter
  lauf "${art}_111_keine_mit" $art ja 1 "lyxc: TMR ohne Mehrheit, alle drei Kopien verschieden " 'poke64(p, 5); poke64(p + KB, 6); poke64(p + KC, 7); PrintLn(k);'
  # CRC-Byte der Kopie A entspricht der Referenz CRC-8(11) = 173
  lauf "${art}_crc_wert" $art ja 0 "173 " "PrintLn(peek8($CA));"
done

# IR-Ziel: laut abgelehnt, kein Stillschweigen
printf 'fn main(): int64 { @redundant var k: int64 := 11; return k; }\n' > "$TMP/arm.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 --tmr-pruefbits "$TMP/arm.lyx" -o "$TMP/arm" >/dev/null 2>"$TMP/arm.err"; then
  no arm64_abgelehnt "ohne Fehler"
elif grep -q "nur auf --target=linux" "$TMP/arm.err"; then ok arm64_abgelehnt
else no arm64_abgelehnt "Meldung fehlt: $(head -c 120 "$TMP/arm.err")"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
