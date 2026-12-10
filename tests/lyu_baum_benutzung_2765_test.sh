#!/bin/bash
# #2765/#2766  Der Baumpruefer zaehlte Dateien und pruefte exportierte NAMEN --
#              und war fuer zwei kaputte Baeume gruen:
#
#   #2765  win64: "513 .lyu, 0 ohne Erklaerung" und nicht konsumierbar; schon
#          `import std.io;` scheiterte am StringBuilder-Layout (24/0 gegen 32/1).
#   #2766  x86_64: "511 Units tragen jeden exportierten Namen", und gegen den
#          Baum liess sich keine LyxVision-Anwendung bauen -- die Methoden von
#          TApplication hatten im Erzeugnis keinen Rumpf. Der NAME war da, der
#          Code dahinter nicht.
#
# Seit dem Ausbau uebersetzt tools/lyu_baum_pruefen.sh gegen den fertigen Baum
# und fuehrt auf dem eigenen Ziel zusaetzlich aus. Dieser Test haelt beides im
# Lauf: er fuhr bisher nur unter `make package`, also hat ihn beim Entwickeln
# niemand gesehen.
#
# Geprueft wird, dass die Pruefung WIRKT -- nicht nur, dass sie durchlaeuft:
# ein Gatter, das immer gruen meldet, waere von einem reinen rc-Test erfuellt.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
# #1294: Ressourcengrenze um jeden lyxc-Aufruf. Hier uebersetzt nicht dieses
# Script, sondern der Pruefer -- deshalb wird der umhuellte Compiler per
# `export` an ihn weitergegeben, statt eine zweite Grenze zu bauen. Der
# Pruefer liest ${LYXC:-...} und nimmt ihn damit auf.
LYXC="${LYXC:-$ROOT/lyxc}"
LYXC_TIMEOUT="${LYXC_TIMEOUT:-300}"      # die Laufprobe importiert lyxvision
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

BAUM="lyx-compiler/usr/include/lyx/units/x86_64"
if [ ! -d "$BAUM" ]; then
  echo "SKIP: $BAUM fehlt"
  echo "--- 0 PASS, 0 FAIL"
  exit 0
fi

# ── 1) Der versionierte x86_64-Baum muss benutzbar sein
bash tools/lyu_baum_pruefen.sh x86_64 > "$T/x86.out" 2>&1
rc=$?
if [ "$rc" -eq 0 ]; then
  pr ok "der versionierte x86_64-Baum besteht den Pruefer (rc=0)"
else
  pr no "der x86_64-Baum besteht den Pruefer NICHT (rc=$rc): $(grep -E 'FEHLER' "$T/x86.out" | head -1)"
  # Die URSACHE mitgeben, nicht nur die Schlagzeile. Der Pruefer rueckt die
  # ersten Zeilen des lyxc-Protokolls ein; ohne sie stand im CI-Lauf nur
  # "eine Uebersetzung GEGEN den Baum scheitert", und die Meldung des
  # Compilers -- also das einzige, was weiterhilft -- blieb im Temp-Verzeichnis
  # des Pruefers liegen und war nach dem Lauf fort.
  echo "    --- Ausgabe des Pruefers ---"
  sed 's/^/    /' "$T/x86.out"
  echo "    --- Ende ---"
fi

# Die beiden Stufen muessen GELAUFEN sein. Ohne diese Pruefung waere der Test
# auch dann gruen, wenn die Benutzungspruefung stillschweigend uebersprungen
# wird -- genau die Art stiller Default, die #2765 und #2766 durchgelassen hat.
if grep -q "Benutzung -- eine Uebersetzung gegen den Baum gelingt" "$T/x86.out"; then
  pr ok "Stufe 1 ist gelaufen: gegen den Baum wurde uebersetzt (#2765)"
else
  pr no "Stufe 1 fehlt in der Ausgabe -- die Uebersetzungspruefung lief nicht"
fi
if grep -q "Benutzung -- ein Programm aus dem Baum LAEUFT" "$T/x86.out"; then
  pr ok "Stufe 2 ist gelaufen: ein Programm aus dem Baum wurde AUSGEFUEHRT (#2766)"
else
  pr no "Stufe 2 fehlt in der Ausgabe -- die Laufpruefung lief nicht"
fi

# ── 2) Gegenprobe: das Gatter muss rot werden koennen
#
# Mit einem Compiler, den es nicht gibt, darf der Pruefer NICHT gruen melden.
# Das beweist, dass die Stufen am Ergebnis haengen und nicht bloss Text
# ausgeben. (Die eigentliche Gegenprobe -- derselbe Baum mit dem Compiler VOR
# dem Fix von #2766 -- ist im PR dokumentiert; sie braucht ein zweites Binary
# und gehoert nicht in den Dauerlauf.)
# Als `env`-Vorspann und nicht als Zuweisung am Zeilenanfang: letzteres ist in
# tests/ verboten (tests/lyxc_umgebung_test.sh), damit kein Test den Compiler
# fest verdrahtet und ein von aussen gesetztes LYXC ueberfaehrt. Dieser Test
# verdrahtet nichts -- er gibt dem Pruefer FUER DIESE EINE MESSUNG einen Pfad,
# den es nicht gibt, und misst, dass das Gatter darauf reagiert. Alle echten
# Messungen darueber laufen ueber den Pruefer, der ${LYXC:-...} liest und ein
# aeusseres LYXC damit respektiert.
env LYXC=/nonexistent/lyxc bash tools/lyu_baum_pruefen.sh x86_64 > "$T/kaputt.out" 2>&1
rc2=$?
if [ "$rc2" -ne 0 ]; then
  pr ok "ohne Compiler meldet der Pruefer rot (rc=$rc2)"
else
  pr no "ohne Compiler meldet der Pruefer GRUEN -- das Gatter haengt an nichts"
fi

# ── 3) Der Zaehlteil muss weiter berichten, was er berichtete
if grep -qE "^x86_64: [0-9]+ \.lyu, [0-9]+ ausgenommen, [0-9]+ ohne Erklaerung" "$T/x86.out"; then
  pr ok "die Zaehlung berichtet unveraendert weiter"
else
  pr no "die Zaehlzeile fehlt: $(head -2 "$T/x86.out" | tr '\n' ' ')"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: der Baumpruefer uebersetzt gegen den Baum und fuehrt aus; beide Stufen haengen am Ergebnis (#2765, #2766)"
