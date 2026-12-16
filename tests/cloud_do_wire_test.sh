#!/usr/bin/env bash
# tests/cloud_do_wire_test.sh — #3329 (Spaces: SigV4) und #3330 (DO-Nutzlasten).
#
# Wirkung statt Rueckgabewert: die Schreibwege laufen im Compiler-Erzeugnis
# gegen einen Loopback-Server, der Methode, Ziel, Kopfzeilen und Rumpf jeder
# Anfrage aufzeichnet. Geprueft wird am Draht:
#   - jede Spaces-Anfrage traegt eine SigV4-Authorization, die unabhaengig
#     nachgerechnet wird (tests/lib/cloud_do_wire.py, hashlib/hmac);
#   - die Presign-URL traegt eine Signatur, die ebenso nachgerechnet wird;
#   - die AWS-Referenz (SigV4-Presign-Beispiel der Dokumentation) ergibt
#     aeeed9bb... und reagiert auf ein geaendertes Geheimnis;
#   - die DO-Schreibfunktionen senden die uebergebenen IDs/Regeln/Groessen
#     (zwei verschiedene Aufrufe -> zwei verschiedene Rumpfe), leere Listen
#     nur auf ausdruecklichen Wunsch, DELETE mit Rumpf.
# Der Socket-Weg wird im KOPIERTEN std-Baum auf 127.0.0.1 umgebogen; alles
# darueber (Host, Pfad, Kopfzeilen, Rumpf, Signatur) ist der echte Code.
# Nur Fake-Schluessel, nur Loopback, kein Zugriff auf DigitalOcean.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0

ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

PY="python3 -B -I $ROOT/tests/lib/cloud_do_wire.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cloud_do_wire.XXXXXX")" || { echo "FAIL mktemp"; exit 1; }
trap 'rm -rf "$WORK"' EXIT

PORT="$(python3 -B -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
cp -r "$ROOT/std" "$WORK/std" || { echo "FAIL kopie"; exit 1; }
if $PY patch "$WORK/std" "$PORT"; then ok "Socket-Weg im Kopie-std auf Loopback umgebogen"
else no "patch" "Umbiegen fehlgeschlagen"; echo "Ergebnis: $PASS ok, $FAIL rot"; exit 1; fi

# Aus dem Arbeitsverzeichnis des Kopie-Baums uebersetzen: der Import-Aufloeser
# nimmt das CWD vor --std-path, sonst mischen sich die Originale ein.
cp "$ROOT/tests/cloud_do/wire_do.lyx" "$ROOT/tests/cloud_do/wire_spaces.lyx" "$WORK/"
for prog in wire_do wire_spaces; do
  if (cd "$WORK" && "$LYXC" "$prog.lyx" --std-path="$WORK" -o "$prog") >"$WORK/$prog.cc" 2>&1 && [ -x "$WORK/$prog" ]; then
    ok "$prog uebersetzt"
  else
    no "$prog uebersetzt" "lyxc rc!=0 (siehe $WORK/$prog.cc)"
    echo "Ergebnis: $PASS ok, $FAIL rot"; exit 1
  fi
done

# --- DO: Schreibfunktionen (#3330) --------------------------------------------
$PY serve "$PORT" "$WORK/do.log" 12 &
SRV=$!
sleep 1
(cd "$WORK" && ulimit -v 4000000 && timeout 60 ./wire_do >"$WORK/do.out" 2>"$WORK/do.err"); rc=$?
wait "$SRV"
if [ "$rc" -eq 0 ]; then ok "wire_do lauft (rc 0)"; else no "wire_do lauft" "rc=$rc"; fi
if diff -u "$ROOT/tests/cloud_do/wire_do.out" "$WORK/do.out" >"$WORK/do.diff"; then
  ok "wire_do: Rueckgabewerte wie erwartet (Aufrufe ohne Wirkung liefern 0)"
else no "wire_do Rueckgabewerte" "$(head -c 400 "$WORK/do.diff")"; fi
if $PY expect "$WORK/do.log" "$ROOT/tests/cloud_do/wire_do.spec" >"$WORK/do.exp"; then
  ok "wire_do: Methode, Ziel und Rumpf je Anfrage ($(cat "$WORK/do.exp"))"
else no "wire_do Anfragen" "$(cat "$WORK/do.exp")"; fi

# --- Spaces: SigV4 (#3329) ----------------------------------------------------
export CLOUD_DO_TEST_KEY="AKIDEXAMPLE0000000000"
export CLOUD_DO_TEST_SECRET="wJalrTESTSECRET0000000000000000000000"
$PY serve "$PORT" "$WORK/spaces.log" 6 &
SRV=$!
sleep 1
(cd "$WORK" && ulimit -v 4000000 && timeout 60 ./wire_spaces >"$WORK/spaces.out" 2>"$WORK/spaces.err"); rc=$?
wait "$SRV"
if [ "$rc" -eq 0 ]; then ok "wire_spaces lauft (rc 0)"; else no "wire_spaces lauft" "rc=$rc"; fi
grep -v '^https://' "$WORK/spaces.out" > "$WORK/spaces.filtered"
if diff -u "$ROOT/tests/cloud_do/wire_spaces.out" "$WORK/spaces.filtered" >"$WORK/spaces.diff"; then
  ok "wire_spaces: Rueckgabewerte und AWS-Referenz wie erwartet"
else no "wire_spaces Rueckgabewerte" "$(head -c 400 "$WORK/spaces.diff")"; fi
if $PY expect "$WORK/spaces.log" "$ROOT/tests/cloud_do/wire_spaces.spec" >"$WORK/spaces.exp"; then
  ok "wire_spaces: Methode, Ziel und Rumpf je Anfrage ($(cat "$WORK/spaces.exp"))"
else no "wire_spaces Anfragen" "$(cat "$WORK/spaces.exp")"; fi
sig_ok=1
while IFS= read -r line; do
  $PY sigv4 "$line" >/dev/null || sig_ok=0
done < "$WORK/spaces.log"
if [ "$sig_ok" -eq 1 ]; then ok "SigV4-Authorization jeder Spaces-Anfrage stimmt mit der Nachrechnung"
else no "SigV4-Authorization" "$(while IFS= read -r l; do $PY sigv4 "$l"; done < "$WORK/spaces.log" | grep FALSCH | head -3)"; fi
URL="$(grep '^https://' "$WORK/spaces.out")"
if [ -n "$URL" ] && $PY presign "$URL" "$CLOUD_DO_TEST_SECRET" >/dev/null; then
  ok "Presign-URL: Signatur stimmt mit der Nachrechnung"
else no "Presign-URL" "URL fehlt oder Signatur falsch"; fi
if grep -q "X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404" "$WORK/spaces.out"; then
  ok "AWS-Referenz (Presign-Beispiel der Dokumentation) reproduziert"
else no "AWS-Referenz" "Signatur aeeed9bb... nicht gefunden"; fi
if grep -q "Spaces: spacesKey/spacesSecret fehlen" "$WORK/spaces.err"; then
  ok "fehlende Schluessel: Fehlermeldung statt unsignierter Anfrage"
else no "fehlende Schluessel" "keine Fehlermeldung in stderr"; fi

echo "Ergebnis: $PASS ok, $FAIL rot"
[ "$FAIL" -eq 0 ]
