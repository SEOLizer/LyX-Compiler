#!/usr/bin/env bash
# tools/build_zip.sh — portables ZIP aus einem Auslieferbaum, ohne Installer.
#
#   build/lyxc-<version>-<backend>-portabel.zip
#
# Im Archiv liegt EIN oberster Ordner (lyxc-<version>-<backend>), darin der
# Baum aus tools/build_dist.sh plus die Teile, die sonst ein Installer
# uebernimmt:
#
#   lyxc.cmd / lyxc.ps1     Starter: setzt --std-path auf den entpackten Baum
#                           und --target/--format fuer dieses Ziel vor
#   PORTABEL.txt            wie man das Archiv benutzt, ohne etwas zu
#                           installieren (CRLF, damit Notepad es lesbar zeigt)
#
# Warum ein eigener Starter: er legt --std-path auf den entpackten Baum und
# nennt Ziel und Format ausdruecklich. Bis 1.3.4H war das zwingend -- ohne
# --target=win64 --format=pe erzeugte auch die Windows-Binary ein Linux-ELF; seit
# #3197 gilt ohne --target das Host-System. Die Vorbelegung bleibt, damit der
# Starter auch mit einem aelteren lyxc.exe im Baum dasselbe tut.
#
# Der Pfad im Starter ist RELATIV zum Ordner des Starters (%~dp0). Ein
# portables Archiv darf keinen festen Platz im Dateisystem voraussetzen.
#
# Aufruf:
#   tools/build_zip.sh                  # win64
#   tools/build_zip.sh win64 windows-arm64
#
# Umgebung:
#   ZIP_NUR_PACKEN=1   den Baum NICHT bauen, nur packen. Fehlt er, bricht der
#                      Lauf ab — ein leeres Archiv waere schlimmer als keins.
#   ZIP_AUSGABE=<dir>  Zielverzeichnis des Archivs (Vorgabe build/)
#   ZIP_BAUM=<dir>     Auslieferbaum, der gepackt wird (Vorgabe build/<backend>).
#                      Nur zusammen mit ZIP_NUR_PACKEN=1 sinnvoll; der Test
#                      tests/zip_portabel_test.sh packt damit einen eigenen
#                      Minimalbaum, statt den echten anzufassen.
#   ZIP_MIN_LYU=<n>    Untergrenze fuer die Zahl der .lyu im Archiv (Vorgabe
#                      400). Nur fuer den Test herabzusetzen.
#   Alles Weitere (LYXC, JOBS, UNITS_ZIEL, DIST_VERSION_EGAL) reicht dieses
#   Skript unveraendert an tools/build_dist.sh durch.
#
# Rueckgabe: 0 nur, wenn das Archiv entsteht UND die Pruefung am Archiv selbst
# durchgeht (unzip -t, Compiler-Binary mit MZ-Signatur, Starter vorhanden,
# Units gezaehlt). Geprueft wird am ERZEUGNIS, nicht am Baum daneben.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AUS="${ZIP_AUSGABE:-$ROOT/build}"
NUR_PACKEN="${ZIP_NUR_PACKEN:-0}"
MIN_LYU="${ZIP_MIN_LYU:-400}"

# Ein gesetzter ZIP_BAUM neben einem Bau waere zweideutig: gebaut wuerde nach
# build/<backend>, gepackt aber der fremde Baum — das Archiv traege dann nicht,
# was der Lauf erzeugt hat.
if [ -n "${ZIP_BAUM:-}" ] && [ "${ZIP_NUR_PACKEN:-0}" != "1" ]; then
  echo "FEHLER: ZIP_BAUM gilt nur zusammen mit ZIP_NUR_PACKEN=1." >&2
  exit 1
fi

command -v zip   >/dev/null || { echo "FEHLER: 'zip' fehlt (apt install zip)."     >&2; exit 1; }
command -v unzip >/dev/null || { echo "FEHLER: 'unzip' fehlt (apt install unzip)." >&2; exit 1; }

# Nur Ziele, fuer die ein ZIP die richtige Auslieferform ist. Ein unixartiges
# Ziel gehoert als .deb bzw. als Tar-Baum ausgeliefert; ein ZIP mit lyxc.cmd
# darin waere dort irrefuehrend.
#   backend|binaername|target|format
ZIP_ZIELE=(
  "win64|lyxc.exe|win64|pe"
  "windows-arm64|lyxc.exe|windows-arm64|pe"
)

zeile_fuer() {
  local n="$1" z
  for z in "${ZIP_ZIELE[@]}"; do [ "${z%%|*}" = "$n" ] && { echo "$z"; return 0; }; done
  return 1
}

crlf() {  # Textdatei an Ort und Stelle auf CRLF bringen
  sed -i 's/\r\{0,1\}$/\r/' "$1"
}

ein_ziel() {
  local name="$1" z binname target format
  z="$(zeile_fuer "$name")" || {
    echo "FEHLER: '$name' ist kein ZIP-Ziel. Moeglich: $(for x in "${ZIP_ZIELE[@]}"; do printf '%s ' "${x%%|*}"; done)" >&2
    echo "        Fuer unixartige Ziele gibt es 'make deb' bzw. den Baum aus 'make dist'." >&2
    return 1
  }
  IFS='|' read -r _ binname target format <<<"$z"

  local BAUM="${ZIP_BAUM:-$ROOT/build/$name}"
  if [ "$NUR_PACKEN" = "1" ]; then
    [ -d "$BAUM" ] || { echo "FEHLER: ZIP_NUR_PACKEN=1, aber $BAUM fehlt. Erst 'make dist-$name'." >&2; return 1; }
    echo "=== $name: Baum wird uebernommen, wie er ist ($BAUM)"
  else
    echo "=== $name: Auslieferbaum bauen"
    bash "$ROOT/tools/build_dist.sh" "$name" || {
      echo "FEHLER: tools/build_dist.sh $name ist rot — kein Archiv aus einem unvollstaendigen Baum." >&2
      return 1
    }
  fi

  local VERSION
  VERSION="$(sed -n '1s/^lyxc //p' "$BAUM/VERSION" 2>/dev/null)"
  [ -n "$VERSION" ] || { echo "FEHLER: $BAUM/VERSION nennt keine Version." >&2; return 1; }

  local STAMM="lyxc-$VERSION-$name"
  local ZIEL="$AUS/$STAMM-portabel.zip"
  local TMP; TMP="$(mktemp -d "$ROOT/.zipbau.XXXXXX")" || return 1

  mkdir -p "$TMP/$STAMM"
  cp -a "$BAUM/." "$TMP/$STAMM/"
  # Das Archiv ist eine MOMENTAUFNAHME: Baureste aus dem Quellbaum gehoeren
  # nicht hinein.
  rm -f "$TMP/$STAMM"/.lyu_bau_*.log
  # bin/ ist das Verzeichnis, das der Nutzer in PATH aufnimmt; ein Bauprotokoll
  # darin sieht aus wie ein Werkzeug. Die Warnungen des Compilerbaus stehen
  # ohnehin als COMPILER-WARNUNGEN.txt in der obersten Ebene.
  rm -f "$TMP/$STAMM"/bin/compiler-bau.log

  if [ ! -f "$TMP/$STAMM/bin/$binname" ]; then
    echo "FEHLER: $BAUM/bin/$binname fehlt — ein Archiv ohne Compiler ist keins." >&2
    rm -rf "$TMP"; return 1
  fi

  # ── Starter ────────────────────────────────────────────────────────────────
  cat > "$TMP/$STAMM/lyxc.cmd" <<CMD
@echo off
rem lyxc $VERSION — portabler Starter ($name).
rem
rem Setzt --std-path auf den Unit-Baum NEBEN dieser Datei und belegt
rem --target/--format vor. (Bis 1.3.4H erzeugte lyxc ohne diese Schalter auch
rem unter Windows ein Linux-ELF statt einer .exe; seit #3197 gilt das Host-System.)
rem
rem   lyxc.cmd prog.lyx -o prog.exe
rem
rem Wer bewusst ein anderes Ziel will, ruft bin\\$binname direkt auf.
setlocal
set "LYXROOT=%~dp0"
"%LYXROOT%bin\\$binname" --std-path="%LYXROOT%include\\lyx\\units" --target=$target --format=$format %*
exit /b %ERRORLEVEL%
CMD
  crlf "$TMP/$STAMM/lyxc.cmd"

  cat > "$TMP/$STAMM/lyxc.ps1" <<PS1
# lyxc $VERSION — portabler Starter fuer PowerShell ($name).
# Gleiche Vorbelegung wie lyxc.cmd; siehe PORTABEL.txt.
\$LyxRoot = Split-Path -Parent \$MyInvocation.MyCommand.Path
& (Join-Path \$LyxRoot 'bin\\$binname') "--std-path=\$(Join-Path \$LyxRoot 'include\\lyx\\units')" '--target=$target' '--format=$format' @args
exit \$LASTEXITCODE
PS1
  crlf "$TMP/$STAMM/lyxc.ps1"

  # ── Anleitung ──────────────────────────────────────────────────────────────
  cat > "$TMP/$STAMM/PORTABEL.txt" <<TXT
lyxc $VERSION — portables Archiv fuer $name
===========================================================================

Dieses Archiv installiert NICHTS. Es wird entpackt und laeuft aus dem
Ordner, in dem es liegt — auch von einem USB-Stick. Es schreibt weder in die
Registry noch nach %ProgramFiles%, und es setzt PATH nicht dauerhaft.

1) Entpacken
---------------------------------------------------------------------------
Rechtsklick auf das Archiv -> "Alle extrahieren". Es entsteht genau ein
Ordner: $STAMM

Windows markiert heruntergeladene Archive als blockiert. Zeigt der Explorer
in den Eigenschaften des ZIP eine Schaltflaeche "Zulassen" (Unblock), erst
dort klicken, dann entpacken — sonst startet die .exe kommentarlos nicht.

2) Uebersetzen
---------------------------------------------------------------------------
In der Eingabeaufforderung in den entpackten Ordner wechseln:

    lyxc.cmd examples\\hello_world.lyx -o hello_world.exe
    hello_world.exe

In der PowerShell:

    .\\lyxc.ps1 examples\\hello_world.lyx -o hello_world.exe

lyxc.cmd belegt drei Dinge vor:

    --std-path=<dieser Ordner>\\include\\lyx\\units
    --target=$target
    --format=$format

--target und --format sind mit diesem Compiler nicht mehr zwingend (ohne
--target gilt das System, fuer das er gebaut ist; #3197). Bis 1.3.4H erzeugte
auch bin\\$binname ohne sie ein Linux-ELF und keine .exe -- der Starter belegt
sie weiter vor, damit er mit jedem Compilerstand dasselbe tut.

3) Aufruf von ueberall (optional, nicht dauerhaft)
---------------------------------------------------------------------------
Nur fuer das geoeffnete Fenster:

    set PATH=%CD%;%PATH%

Dauerhaft: den entpackten Ordner in den Benutzer-PATH aufnehmen
(Systemsteuerung -> Umgebungsvariablen). Dann ruft "lyxc" von jedem
Verzeichnis aus diesen Starter auf.

4) Was im Ordner liegt
---------------------------------------------------------------------------
    lyxc.cmd, lyxc.ps1              Starter mit vorbelegten Schaltern
    bin\\$binname                    Compiler fuer $name
    bin\\*                           Hilfswerkzeuge (WERKZEUGE-STATUS.txt)
    include\\lyx\\units\\**.lyu        vorkompilierte Standardbibliothek
    share\\lyx\\pci.ids               Datendatei
    examples\\**                     Beispielquellen (EXAMPLES-STATUS.txt)
    VERSION                         Version, Datum, Commit
    INSTALL.md                      feste Installation statt portabel
    LICENSE, LIZENZEN.txt           Lizenzen je Bestandteil

EXAMPLES-STATUS.txt sagt fuer JEDES mitgelieferte Beispiel, ob es mit diesem
Baum uebersetzt — gemessen beim Bau des Archivs, nicht behauptet. Die
bekannten Luecken dieses Ziels stehen in INSTALL.md unter "Was unter Windows
NOCH NICHT traegt"; sie sind als Issue gefuehrt.

5) Entfernen
---------------------------------------------------------------------------
Ordner loeschen. Mehr ist nicht entstanden.
TXT
  crlf "$TMP/$STAMM/PORTABEL.txt"

  # Die uebrigen Textdateien des Baums ebenfalls auf CRLF: sie werden unter
  # Windows gelesen. Binaerdateien bleiben unangetastet — die Auswahl laeuft
  # ueber die Endung in der obersten Ebene, nicht ueber eine Inhaltsheuristik.
  local f
  while IFS= read -r f; do crlf "$f"; done < <(
    find "$TMP/$STAMM" -maxdepth 1 -type f \( -name '*.txt' -o -name '*.md' -o -name 'VERSION' -o -name 'LICENSE*' \)
  )

  # ── packen ─────────────────────────────────────────────────────────────────
  mkdir -p "$AUS"
  rm -f "$ZIEL"
  if ! ( cd "$TMP" && zip -r -q -9 "$ZIEL" "$STAMM" ); then
    echo "FEHLER: zip ist gescheitert." >&2; rm -rf "$TMP"; return 1
  fi
  rm -rf "$TMP"

  # ── Pruefung AM ARCHIV ─────────────────────────────────────────────────────
  local fehler=0
  unzip -tqq "$ZIEL" >/dev/null 2>&1 || { echo "FEHLER: unzip -t meldet das Archiv als defekt." >&2; fehler=1; }

  local liste; liste="$(unzip -Z1 "$ZIEL" 2>/dev/null)"
  local oberste; oberste="$(printf '%s\n' "$liste" | cut -d/ -f1 | sort -u | wc -l)"
  [ "$oberste" -eq 1 ] || { echo "FEHLER: $oberste oberste Eintraege — ein portables Archiv traegt genau einen Ordner." >&2; fehler=1; }

  local e
  for e in "$STAMM/lyxc.cmd" "$STAMM/lyxc.ps1" "$STAMM/PORTABEL.txt" "$STAMM/VERSION" "$STAMM/LICENSE" "$STAMM/bin/$binname"; do
    # KEINE Pipe in die Pruefung: `grep -q` bricht beim ersten Treffer ab,
    # das schreibende printf faengt sich SIGPIPE, und `set -o pipefail` macht
    # daraus rc 141 -- die Pruefung meldete damit genau die Eintraege als
    # fehlend, die WEIT VORNE im Archiv stehen (lyxc.cmd an Platz 5,
    # bin/lyxc.exe an Platz 123), waehrend die hinteren durchgingen. Ein
    # Here-String schreibt nicht und kann nicht brechen.
    grep -qxF "$e" <<<"$liste" || { echo "FEHLER: $e fehlt im Archiv." >&2; fehler=1; }
  done

  # Der Compiler im Archiv muss eine PE-Datei sein. Genau das ist unter win64
  # schon falsch gewesen (ELF statt PE, wenn --format=pe fehlt), deshalb wird
  # die Signatur am entpackten Byte gelesen und nicht dem Dateinamen geglaubt.
  local magic
  magic="$(unzip -p "$ZIEL" "$STAMM/bin/$binname" 2>/dev/null | head -c2 | od -An -tx1 | tr -d ' \n')"
  [ "$magic" = "4d5a" ] || { echo "FEHLER: $STAMM/bin/$binname beginnt mit '$magic' statt '4d5a' (MZ) — das ist keine Windows-Binary." >&2; fehler=1; }

  # Der Starter muss die beiden Schalter WIRKLICH tragen; eine Datei namens
  # lyxc.cmd ohne sie waere der stille Default, gegen den sie geschrieben ist.
  local cmdtext; cmdtext="$(unzip -p "$ZIEL" "$STAMM/lyxc.cmd" 2>/dev/null | tr -d '\r')"
  grep -q -- "--target=$target" <<<"$cmdtext"  || { echo "FEHLER: lyxc.cmd belegt --target=$target nicht vor."  >&2; fehler=1; }
  grep -q -- "--format=$format" <<<"$cmdtext"  || { echo "FEHLER: lyxc.cmd belegt --format=$format nicht vor."  >&2; fehler=1; }
  grep -q -- '--std-path=' <<<"$cmdtext"       || { echo "FEHLER: lyxc.cmd belegt --std-path nicht vor."        >&2; fehler=1; }

  local n_lyu; n_lyu="$(printf '%s\n' "$liste" | grep -c '\.lyu$')"
  [ "$n_lyu" -ge "$MIN_LYU" ] || { echo "FEHLER: nur $n_lyu .lyu im Archiv (erwartet >= $MIN_LYU) — der Unit-Baum ist unvollstaendig." >&2; fehler=1; }

  local n_bsp; n_bsp="$(printf '%s\n' "$liste" | grep -c '^'"$STAMM"'/examples/.*\.lyx$')"

  if [ "$fehler" -ne 0 ]; then
    echo "  == $name: Archiv ist ROT, bleibt zur Ansicht liegen: $ZIEL" >&2
    return 1
  fi
  printf '  == %s fertig: %s (%s, %s Dateien, %s .lyu, %s Beispiele)\n' \
    "$name" "$ZIEL" "$(du -h "$ZIEL" | cut -f1)" "$(printf '%s\n' "$liste" | wc -l)" "$n_lyu" "$n_bsp"
  return 0
}

if [ $# -gt 0 ]; then WUNSCH=("$@"); else WUNSCH=("win64"); fi
GESAMT=0
for b in "${WUNSCH[@]}"; do ein_ziel "$b" || GESAMT=1; done
exit "$GESAMT"
