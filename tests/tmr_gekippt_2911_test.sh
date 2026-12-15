#!/usr/bin/env bash
# tests/tmr_gekippt_2911_test.sh -- TmrGekippt() (#2911, LF-01 Kern): zaehlt die globalen
# @redundant-Variablen, deren Kopien nicht uebereinstimmen, OHNE einzugreifen. Geprueft
# wird die Wirkung: Zahl je Lage, verfaelschte Kopien bleiben unverheilt stehen, ein
# 1/1/1-Fall bricht NICHT ab. Auf arm64/riscv bricht der Aufruf laut ab (nicht umgesetzt).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME BODY ERWARTET -- zwei globale @redundant-Variablen g und h, x86, rc 0
lauf() {
  printf 'import src.std.io;\n@redundant var g: int64 := 11;\n@redundant var h: int64 := 22;\nfn main(): int64 {\n  var pg: int64 := @g;\n  var ph: int64 := @h;\n  %s\n  return 0;\n}\n' "$2" > "$TMP/c.lyx"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c.$1" >/dev/null 2>&1; then no "$1" "uebersetzt nicht"; return; fi
  out="$("$TMP/c.$1" 2>/dev/null)"; rc=$?
  got="$(echo "$out" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "rc=$rc got='$got' want='$3'"; fi
}

lauf gesund 'PrintLn(TmrGekippt());' "0"
# B von g verfaelscht: 1 gekippt, und B bleibt verfaelscht (nicht geheilt)
lauf eine_gekippt 'poke64(pg + 4096, 5); PrintLn(TmrGekippt()); PrintLn(peek64(pg + 4096));' "1 5"
# zweimal lesen aendert nichts: keine Heilung, kein Zaehler
lauf zweimal_lesen_gleich 'poke64(pg + 4096, 5); PrintLn(TmrGekippt()); PrintLn(TmrGekippt());' "1 1"
# zwei verschiedene Variablen gekippt: 2
lauf zwei_variablen 'poke64(pg + 4096, 5); poke64(ph + 8192, 7); PrintLn(TmrGekippt());' "2"
# 1/1/1 in g: zaehlt 1 und bricht NICHT ab (die Auswertung greift nicht ein)
lauf dreifach_verschieden 'poke64(pg, 1); poke64(pg + 4096, 2); poke64(pg + 8192, 3); PrintLn(TmrGekippt()); PrintLn(peek64(pg));' "1 1"

# auf arm64 laut abbrechen, nicht still 0 liefern
printf 'import src.std.io;\nfn main(): int64 {\n  @redundant var k: int64 := 11;\n  var c: int64 := TmrGekippt();\n  PrintLn(c);\n  return 0;\n}\n' > "$TMP/a.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/a.lyx" -o "$TMP/a.bin" >/dev/null 2>"$TMP/a.err"; then no "arm64-abgelehnt" "ohne Fehler"; else
  grep -q "TmrGekippt" "$TMP/a.err" && ok "arm64-abgelehnt" || no "arm64-abgelehnt" "keine Meldung"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
