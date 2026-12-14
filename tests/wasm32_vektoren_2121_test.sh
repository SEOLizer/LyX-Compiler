#!/bin/bash
# tests/wasm32_vektoren_2121_test.sh — #2121: die Abnahme, die der Melder im
# Issue verlangt hat.
#
# Im Issue steht unter "Prüfung durch das Projekt" wörtlich: dieselben
# Testvektoren (tests/crypto/*_vectors.txt) unter Node/Chrome/Firefox, dazu
# die Konstantzeit-Messung (tools/welch_t.py) gegen die x86-64-Ergebnisse.
# Genau das läuft hier.
#
# WO DIE VEKTOREN LIEGEN: nicht in aurum. Sie gehören dem meldenden Projekt
# (lyx-nexuschat) und werden NUR GELESEN; geschrieben wird ausschließlich in
# ein eigenes Arbeitsverzeichnis. Fehlt das Nachbarprojekt, ist der Test SKIP
# und nicht grün — ein Lauf ohne Vektoren belegt nichts.
#
# WAS GEMESSEN WIRD
#   1. Alle Vektorzeilen im wasm-Modul, mit AUSGEWERTETEM Gültig-Flag:
#      eine 0 in Spalte 2 heißt Negativvektor und MUSS abgewiesen werden.
#      Ohne diese Seite wäre der Lauf auch von einer Umsetzung bestanden,
#      die alles annimmt (#1823: beide Seiten messen).
#   2. Dieselbe Prüfung in Chrome und Firefox, mit DEMSELBEN Prüfkern
#      (tests/wasm/vektorkern.mjs) — zwei Fassungen würden zwei Dinge messen.
#   3. Konstantzeit des Tag-Vergleichs im Modul, Welch-t über zwei Klassen im
#      Wechsel, auf BEIDEN V8-Stufen (Liftoff und TurboFan) getrennt, mit
#      Rauschboden (gleich gegen gleich) und mit der GEGENPROBE: ein
#      absichtlich früh ausspringender Vergleich muss als Leck auffallen.
#      Fällt die Gegenprobe nicht auf, misst der Aufbau nichts und der Test
#      ist rot statt grün.
#
# Umfang: in `make test` läuft eine Kappung je Datei (Vollauf dauert Minuten,
# ECDSA und X25519 rechnen im Modul). VEKTOREN_VOLL=1 fährt alle Zeilen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

VEK="${LYX_VEKTOREN:-$ROOT/../lyx-nexuschat/tests/crypto}"
WELCH="${LYX_WELCH:-$ROOT/../lyx-nexuschat/tools/welch_t.py}"
NODE="$(command -v node || command -v nodejs)"
GRENZE="${VEKTOREN_GRENZE:-40}"
[ "${VEKTOREN_VOLL:-0}" = "1" ] && GRENZE=0

if [ -z "$NODE" ]; then
  echo "SKIP: kein node — ein wasm-Modul ohne Ausfuehrung belegt nichts."; exit 0
fi
if [ ! -d "$VEK" ]; then
  echo "SKIP: keine Vektoren unter $VEK (sie gehoeren lyx-nexuschat; LYX_VEKTOREN setzen)."; exit 0
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"; pkill -f "wirt_server.py --wurzel $TMP" 2>/dev/null' EXIT
P=0; F=0
ok()  { echo "PASS: $1"; P=$((P+1)); }
bad() { echo "FAIL: $1${2:+ — $2}"; F=$((F+1)); }

# ---------------------------------------------------------------------------
# Modul bauen
# ---------------------------------------------------------------------------
if ! timeout 300 "$LYXC" --std-path="$ROOT" --target=wasm32 tests/wasm/vektorprobe.lyx -o "$TMP/v.wasm" >"$TMP/bau.log" 2>&1; then
  bad "#2121 Pruefmodul uebersetzen" "$(grep -iE 'error|fehler' "$TMP/bau.log" | head -1)"
  echo "Ergebnis: $P PASS, $F FAIL"; exit 1
fi
ok "#2121 Pruefmodul uebersetzt ($(stat -c%s "$TMP/v.wasm") Byte)"

# ---------------------------------------------------------------------------
# 1. Node
# ---------------------------------------------------------------------------
if timeout 1800 "$NODE" tests/wasm/vektoren.mjs "$TMP/v.wasm" "$VEK" "$GRENZE" > "$TMP/node.log" 2>&1; then
  ok "#2121 Vektoren unter Node: $(grep '^Ergebnis' "$TMP/node.log")"
else
  bad "#2121 Vektoren unter Node" "$(grep -E '^(FEHLER|Ergebnis)' "$TMP/node.log" | head -2 | tr '\n' ' ')"
fi

# ---------------------------------------------------------------------------
# 2. Browser. Beide bekommen dieselben Dateien über einen eigenen kleinen
#    Server (fetch kann file:// nicht) und melden ihr Ergebnis per POST
#    zurück — ein kopfloser Firefox gibt kein DOM heraus.
# ---------------------------------------------------------------------------
BGRENZE="${VEKTOREN_BROWSER_GRENZE:-12}"

# #3150: Die Frist bleibt bei 240 s -- die Last ist NICHT der Grund.
#
# Nachgemessen am 2026-12-14 auf dieser Maschine: die Browsersektion braucht
# auf ruhiger Maschine 6 s und unter acht Dauerlastprozessen (nproc) 16 s, bei
# einer Frist von 240 s. Reine Rechenlast erklaert den Ausfall im
# vollstaendigen Lauf also nicht; die Prämisse "240 s reichen unter vier Jobs
# nicht" ist damit nicht belegt.
#
# Eine an die Jobzahl gebundene Frist (240 s x TEST_JOBS) war ausserdem
# SCHAEDLICH: tests/run_parallel.sh deckelt jeden Test bei TEST_TIMEOUT=900 s
# und meldet daruber "HAENGT". Mit 960 s wurde aus einem 240-s-Fehlschlag ein
# Abbruch nach 900 s ganz ohne Sektionsausgabe -- gemessen im vollen Lauf.
#
# Statt die Frist zu raten, wird der Fehlschlag MESSBAR gemacht: Laufzeit,
# Rueckgabecode des Browsers und die letzte Zeile seiner Ausgabe stehen beim
# naechsten Auftreten im Protokoll. Laeuft der Browser exakt seine Frist aus,
# wartet er (Deadlock); endet er vorher mit einem Code, nennt der Code den
# Grund.
FRIST="${VEKTOREN_FRIST:-240}"
echo "INFO Browserfrist: ${FRIST}s je Browser (#3150)"

browserlauf() {
  local name="$1"; shift
  local W="$TMP/web"; rm -rf "$W"; mkdir -p "$W/vektoren"
  cp tests/wasm/seite_vektoren.html "$W/index.html"
  cp tests/wasm/vektorkern.mjs "$W/"
  cp "$TMP/v.wasm" "$W/vektorprobe.wasm"
  cp "$VEK"/*_vectors.txt "$W/vektoren/" 2>/dev/null
  setsid python3 tests/wasm/wirt_server.py --wurzel "$W" --frist "$FRIST" > "$TMP/srv_$name.log" 2>&1 &
  local sp=$!
  local i=0
  local port=""
  while [ $i -lt 50 ] && [ -z "$port" ]; do
    port=$(awk '/^PORT/{print $2}' "$TMP/srv_$name.log" 2>/dev/null)
    [ -z "$port" ] && { sleep 0.2; i=$((i+1)); }
  done
  if [ -z "$port" ]; then bad "#2121 $name" "Server kam nicht hoch"; return; fi
  local t0=$(date +%s)
  # #3150: Der Browser laeuft mit einem KURZEN TMPDIR.
  #
  # Chrome legt den Unix-Socket seines Process-Singleton unter $TMPDIR ab;
  # `sun_path` fasst 108 Byte. Im vollen Lauf ist $TMPDIR zwei Ebenen tief:
  # tests/run_parallel.sh gibt jedem Test ein eigenes
  # `$TMPDIR/lyxtest-<name>-XXXXXX`, und ein Nachweislauf setzt TMPDIR auf die
  # grosse Platte (hier /home/andreas/tmp-aurum-nachweis, 32 Zeichen). Chrome
  # bricht dann beim Start ab, mit rc 134 (SIGABRT) und 227 Byte Ausgabe:
  #
  #   FATAL:chrome/browser/process_singleton_posix.cc:315] Socket path too long
  #
  # Danach wartete der Wirt seine ganze Frist auf einen Browser, der nicht mehr
  # lebte -- im Protokoll las sich das als "der Browser hat sich in 240 s nicht
  # gemeldet", also als Zeitfensterproblem. Unter dem Standard-TMPDIR (/tmp)
  # war derselbe Test gruen, deshalb allein gruen und nur im Lauf rot.
  #
  # Gemessen am 2026-12-14, vier Varianten, EIN Posten unterschieden:
  #
  #   TMPDIR lang  + Profil kurz -> rc 134      TMPDIR /tmp + Profil kurz -> rc 0
  #   TMPDIR lang  + Profil lang -> rc 134      TMPDIR /tmp + Profil lang -> rc 0
  #
  # Der PROFILPFAD ist also gleichgueltig; nur $TMPDIR zaehlt. Deshalb wird hier
  # nicht das Profil verlegt, sondern dem Browser ein kurzes TMPDIR gegeben.
  local btmp; btmp="$(mktemp -d /tmp/lyxbr-XXXXXX 2>/dev/null || echo /tmp)"
  ( TMPDIR="$btmp" "$@" "http://127.0.0.1:$port/index.html?grenze=$BGRENZE" > "$TMP/${name}_br.log" 2>&1
    echo "$?" > "$TMP/${name}_rc.txt" ) &
  local bp=$!
  wait $sp 2>/dev/null
  local dauer=$(( $(date +%s) - t0 ))
  kill $bp 2>/dev/null
  local brc; brc="$(cat "$TMP/${name}_rc.txt" 2>/dev/null || echo "<gekillt, kein Code>")"
  case "$btmp" in /tmp/lyxbr-*) rm -rf "$btmp" ;; esac
  # #3150: diese Zeile steht IMMER im Protokoll, nicht nur im Fehlerfall --
  # ohne sie liess sich der Ausfall vom 2026-12-14 nicht entscheiden.
  echo "INFO $name: ${dauer}s von ${FRIST}s, rc=$brc, Ausgabe $(wc -c < "$TMP/${name}_br.log") Byte, letzte Zeile: $(tail -1 "$TMP/${name}_br.log" 2>/dev/null | cut -c1-160)"
  local zeile
  zeile=$(grep -m1 '^ERGEBNIS' "$TMP/srv_$name.log")
  case "$zeile" in
    *"falsch=0 unbekannt=0"*) ok "#2121 Vektoren in $name: ${zeile#ERGEBNIS }" ;;
    "")                       bad "#2121 Vektoren in $name" "keine Rueckmeldung nach ${dauer}s (Frist ${FRIST}s), Browser rc=$brc, letzte Zeile: $(tail -1 "$TMP/${name}_br.log" 2>/dev/null | cut -c1-160)" ;;
    *)                        bad "#2121 Vektoren in $name" "$zeile" ;;
  esac
}

CHROME="$(command -v google-chrome || command -v chromium || command -v chromium-browser)"
if [ -n "$CHROME" ]; then
  browserlauf chrome timeout "$FRIST" "$CHROME" --headless=new --disable-gpu --no-sandbox \
    --user-data-dir="$TMP/chromeprofil" --virtual-time-budget=200000 --dump-dom
else
  echo "SKIP: kein Chrome/Chromium gefunden"
fi

FFX="$(command -v firefox)"
if [ -n "$FFX" ]; then
  # Firefox ist hier ein Snap: ein Profil unter /tmp oder in einem
  # VERSTECKTEN Verzeichnis kann es nicht lesen und faellt auf das
  # Standardprofil zurueck ("Firefox is already running").
  FFPROF="$HOME/lyx-wasm-ffprofil"
  rm -rf "$FFPROF"; mkdir -p "$FFPROF"
  browserlauf firefox timeout "$FRIST" "$FFX" --headless --new-instance --profile "$FFPROF"
  rm -rf "$FFPROF"
else
  echo "SKIP: kein Firefox gefunden"
fi

# ---------------------------------------------------------------------------
# 3. Konstantzeit (#2121 Punkt 4)
# ---------------------------------------------------------------------------
if [ ! -f "$WELCH" ]; then
  echo "SKIP: $WELCH fehlt — die Konstantzeit-Messung braucht den Welch-t-Test des Melders."
else
  PIN=""
  command -v taskset >/dev/null && PIN="taskset -c 0"
  PROBEN="${KZ_PROBEN:-3000}"

  messe() {   # messe <stufe> <paar> [sonde] -> Ausgabezeile von welch_t.py
    local stufe="$1"; local paar="$2"; local sonde="$3"
    $PIN "$NODE" $stufe tests/wasm/konstantzeit.mjs "$TMP/v.wasm" "$paar" 200 "$PROBEN" $sonde 2>/dev/null \
      | python3 "$WELCH" 2>&1
  }

  # Gegenprobe ZUERST: ohne sie belegt ein gruenes Ergebnis nichts.
  GEG=$(messe "" "gleich-erstes" "unsicher")
  case "$GEG" in
    *LECK*) ok "#2121 Gegenprobe: der frueh ausspringende Vergleich faellt auf — $GEG" ;;
    *)      bad "#2121 Gegenprobe" "der unsichere Vergleich fiel NICHT auf ($GEG) — die Messung traegt hier nichts, Maschine zu unruhig" ;;
  esac

  if [ "$F" -eq 0 ] || true; then
    for stufe in "" "--liftoff-only"; do
      name="TurboFan"; [ -n "$stufe" ] && name="Liftoff"
      for paar in gleich-gleich gleich-erstes erstes-letztes; do
        Z=$(messe "$stufe" "$paar")
        case "$Z" in
          *LECK*) bad "#2121 Konstantzeit $name/$paar" "$Z" ;;
          *ok*)   ok "#2121 Konstantzeit $name/$paar — $Z" ;;
          *)      bad "#2121 Konstantzeit $name/$paar" "unlesbare Ausgabe: $Z" ;;
        esac
      done
    done
  fi
fi

echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" -eq 0 ] || exit 1
