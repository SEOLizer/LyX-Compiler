#!/usr/bin/env bash
# tests/cloud_3331_3349_test.sh — Wirkungstest fuer std.cloud (#3331, #3349).
#
# Ein lokaler Testserver (tests/lib/cloud_wire_check.py) zeichnet jede Anfrage
# auf; das Lyx-Pruefprogramm (tests/cloud_3331_3349.lyx) ruft die Funktionen
# auf und gibt ihre Rueckgaben aus. Geprueft wird am Verkehr und an den
# Rueckgaben, nicht am Vorhandensein der Funktion:
#
#   #3331  AWSJSONRequest sendet X-Amz-Target und Content-Type, beide stehen
#          in SignedHeaders, und die Signatur stimmt (unabhaengig nachgerechnet).
#          R2-Multipart (Initiate/UploadPart/Complete/Abort) sendet die echten
#          Nutzdaten und die ETags der Teile; Complete meldet Erfolg erst nach
#          Abschluss. R2PublicURL nimmt die Domain entgegen.
#   #3349  PagesDeployDir sendet jede Datei des Verzeichnisses (Inhalt gleich),
#          als POST. KVDeleteBulk sendet genau EINE DELETE-Anfrage mit den
#          Schluesseln als JSON-Array im Rumpf. GCRServiceInvoke leitet den
#          Dienst-URI aus dem Dienstobjekt ab, oder meldet laut, wenn er fehlt.
#
# Keine echten Zugangsdaten, keine Netzzugriffe: der Server laeuft auf
# 127.0.0.1, die Schluessel sind Attrappen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"
SRV_PID=""
cleanup() { [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT

if [ ! -x "$LYXC" ] && ! command -v "$LYXC" >/dev/null 2>&1; then
  echo "SKIP: kein Compiler ($LYXC)"; exit 0
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: python3 fehlt"; exit 0
fi

# 1. Fixture: ein Verzeichnis mit Text- und Binaerdateien, rekursiv.
mkdir -p "$TMP/bundle/sub/deep"
printf '<html>x</html>\n' > "$TMP/bundle/index.html"
printf 'console.log(1)\n' > "$TMP/bundle/sub/app.js"
head -c 3000 /dev/urandom > "$TMP/bundle/sub/deep/data.bin"

# 2. Testserver starten, Port aus der Portdatei lesen (Port 0 = frei).
python3 -I "$ROOT/tests/lib/cloud_wire_check.py" serve "$TMP/log.jsonl" "$TMP/port.txt" &
SRV_PID=$!
for _ in $(seq 1 50); do [ -s "$TMP/port.txt" ] && break; sleep 0.1; done
if [ ! -s "$TMP/port.txt" ]; then echo "FAIL Testserver startet nicht"; exit 1; fi
PORT="$(cat "$TMP/port.txt")"

# 3. Pruefprogramm uebersetzen und mit dem Server laufen lassen.
if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/cloud_3331_3349.lyx" -o "$TMP/prog" >"$TMP/build.log" 2>&1; then
  echo "FAIL Pruefprogramm uebersetzt nicht"; tail -5 "$TMP/build.log"; exit 1
fi
( ulimit -v 4000000; timeout 60 "$TMP/prog" "$PORT" "$TMP/bundle" >"$TMP/out.txt" 2>"$TMP/err.txt" )
rc=$?
if [ "$rc" -ge 124 ]; then echo "FAIL Pruefprogramm rc=$rc"; head -c 400 "$TMP/err.txt"; exit 1; fi

# 4. Aufzeichnung und Rueckgaben pruefen.
python3 -I "$ROOT/tests/lib/cloud_wire_check.py" check "$TMP/log.jsonl" "$TMP/bundle" "$TMP/out.txt"
