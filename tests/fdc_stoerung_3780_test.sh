#!/usr/bin/env bash
# tests/fdc_stoerung_3780_test.sh -- #3780, Abnahme M2: Stoerungsversuche aus
# dem Vertrag gegen die Zeitwache; jede fehlerhafte Variante muss erkannt
# werden, die korrigierte bestehen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "HINWEIS: nur x86-64 Linux"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
Q="$ROOT/tests/fdc/stoerung/wache.lyx"; V="$ROOT/tests/fdc/stoerung/wache.fdc"
baue() { "$LYXC" --std-path="$ROOT" "$1" -o "$2" > "$2.log" 2>&1; }
lauf() { bash "$ROOT/tools/fdc_stoerung.sh" "$V" "$@" 2>/dev/null; }
zahl() { grep -c "\"klasse\":\"$1\"" "$2"; }

baue "$Q" "$TMP/w" || { echo "FAIL Bau: $(tail -3 "$TMP/w.log")"; exit 1; }
if lauf "$TMP/w" > "$TMP/w.jsonl"; then ok; else no "korrigierte Wache" "$(grep -v 'toleriert\|erkannt_behandelt' "$TMP/w.jsonl" | head -3)"; fi
[ "$(zahl toleriert "$TMP/w.jsonl")" -gt 0 ] && [ "$(zahl erkannt_behandelt "$TMP/w.jsonl")" -gt 0 ] && ok || no "Klassen" "$(head -2 "$TMP/w.jsonl")"
# Jede Zeile traegt Version, Folge, Soll, Ist, Zeitgrenze, Klasse, Ausgang.
[ "$(grep -c '"version":"[0-9a-f]\{64\}","ausgang":"frei".*"folge":.*"soll":.*"ist":.*"zeitgrenze_s":2,"klasse":' "$TMP/w.jsonl")" -eq "$(wc -l < "$TMP/w.jsonl")" ] && ok || no "Protokollfelder" "$(head -1 "$TMP/w.jsonl")"

# fehler <name> <Klasse> <sed-Ausdruck>
fehler() {
  sed "$3" "$Q" > "$TMP/f.lyx"
  if cmp -s "$Q" "$TMP/f.lyx"; then no "$1" "Variante greift nicht"; return; fi
  baue "$TMP/f.lyx" "$TMP/f" || { no "$1 Bau" "$(tail -3 "$TMP/f.log")"; return; }
  lauf "$TMP/f" 1 > "$TMP/f.jsonl" && { no "$1" "nicht erkannt"; return; }
  [ "$(zahl "$2" "$TMP/f.jsonl")" -gt 0 ] && ok || no "$1" "keine Klasse $2: $(grep -v 'toleriert\|erkannt_behandelt' "$TMP/f.jsonl" | head -2)"
}
fehler "Grenze um eins zu spaet" unerkannt_falsch 's/alter < g) { return; }/alter <= g) { return; }/'
fehler "Kopie ungeprueft gelesen" unerkannt_falsch 's/^  if (g0 == g1 && g1 == g2) { return g0; }$/  return g0;/'
fehler "Mehrheit falsch" erkannt_falsch 's/if (g0 == g1) { g2 := g0; return g0; }/if (g0 == g1) { g2 := g0; return g2 + 1; }/'
fehler "zwei Kopien: irgendwas" erkannt_falsch 's/^  folgezustand();$/  return g0;/'
fehler "Absturz" abbruch 's/^  folgezustand();$/  var z: int64 := peek64(0);/'
fehler "Wiederanlauf haengt" abbruch 's/^  folgezustand();$/  while (true) { }/'
fehler "Wirkung vor der Pruefung" unerkannt_falsch 's/^  stoere(1);$/  stoere(1);\n  if (alter == g0) { PrintStr("A"c); PrintInt(takt); PrintStr(" "c); gemeldet := true; }/'
# Eine Pruefung, die nie laeuft, und eine nie erreichte Stoerstelle zaehlen nicht.
fehler "Pruefung laeuft nie" nicht_auswertbar 's/^  PrintStr("C "c);$//'
fehler "Stoerstelle nie erreicht" nicht_auswertbar 's/^  stoere(2);$//'

# Fehlerpfad unter denselben Verboten wie der Normalpfad.
sed 's/^  sicher := true;$/  var p: int64 := alloc(64);\n&/' "$Q" > "$TMP/h.lyx"
! baue "$TMP/h.lyx" "$TMP/h" && grep -qi 'heap\|no_heap' "$TMP/h.log" && ok || no "Heap im Fehlerpfad" "$(tail -3 "$TMP/h.log")"
# Ein Vertrag ohne Zeitgrenze erzeugt keine Versuche.
grep -v '^timeout' "$V" > "$TMP/o.fdc"; bash "$ROOT/tools/fdc_stoerung.sh" "$TMP/o.fdc" "$TMP/w" > /dev/null 2>&1; [ $? -eq 2 ] && ok || no "Vertrag ohne Grenze" "nicht abgewiesen"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
