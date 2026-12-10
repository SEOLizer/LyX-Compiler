#!/usr/bin/env bash
# tests/paket_lyu_inhalt_2696_test.sh — #2696: die Paketpruefung sieht einen
# ALTEN Vorkompilatinhalt, nicht nur eine fehlende Datei.
#
# ── Der Anlass ────────────────────────────────────────────────────────────
# Das Paket `lyxc 1.2.53A` lieferte `std/process_ext.lyu` und
# `std/signals.lyu` ohne die Funktionen aus, die die Quellen seit PR #2694
# haben. Gemessen am installierten Paket:
#
#     $ lyxc --std-path=/usr/include/lyx/units/x86_64 probe.lyx -o probe
#     sema error (line 7): undefined function 'Umask'
#
# Die Meldung des Paketbaus war dabei GRUEN — "513 .lyu, 0 ohne Erklaerung",
# denn die Dateien waren da. Sie waren nur alt: neuer als Quelle und `lyxc`
# (Zeitstempel 07:32 gegen 20:36 des Vortags), also hielt `make` sie fuer
# aktuell. Fuer den Nutzer unsichtbar, weil Compiler und Paketversion
# stimmen und nur der Inhalt nicht.
#
# ── Was dieser Test prueft, und was nicht ─────────────────────────────────
# Geprueft wird das WERKZEUG, nicht der Baum: dass
# `tools/lyu_baum_pruefen.sh` eine stale Datei findet UND eine richtige
# durchlaesst. Der Baum selbst wird im Paketbau geprueft, bei jedem `make
# deb`.
#
# Beide Seiten, weil eine Pruefung, die immer FEHLER meldet, den ersten Fall
# auch bestehen wuerde — und eine, die immer besteht, ist genau der Zustand
# vor #2696.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

PRUEF="$ROOT/tools/lyu_baum_pruefen.sh"
ZIEL="$ROOT/lyx-compiler/usr/include/lyx/units/x86_64/std/process_ext.lyu"
QUELLE="$ROOT/std/process_ext.lyx"

if [ ! -f "$PRUEF" ] || [ ! -f "$ZIEL" ] || [ ! -f "$QUELLE" ]; then
  echo "SKIP: Pruefwerkzeug oder Vorkompilatbaum fehlt (make precompile-units)"
  echo "Ergebnis: 0 PASS, 0 FAIL"; exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# #2960: Gearbeitet wird auf einer KOPIE des Baums, nicht auf dem Original.
#
# Dieser Test stellt den Fall "stale Vorkompilat" her, indem er eine Datei
# veraendert. Bis hierher tat er das an der echten, eingecheckten Datei und
# legte sie danach zurueck -- im PARALLELEN Lauf sah waehrenddessen jeder
# andere Test, der gegen den Baum uebersetzt, einen kaputten Baum:
# `make test` meldete tests/lyu_baum_benutzung_2765 rot ("Modul nicht gefunden
# 'std.io'"), einzeln war derselbe Test gruen, und auf einer Maschine mit
# installiertem /usr/include/lyx fiel es ueberhaupt nicht auf. Die Diagnose
# hat zwei CI-Laeufe gekostet.
#
# Der Pruefer nimmt den Baum jetzt aus LYU_BAUM. 28 MB kopieren kostet
# weniger als eine Stunde Suche nach einem Test, der einem anderen unter den
# Fuessen aufraeumt.
BAUM_ORIG="$ROOT/lyx-compiler/usr/include/lyx/units/x86_64"
BAUM_KOPIE="$TMP/baum"
mkdir -p "$BAUM_KOPIE"
cp -r "$BAUM_ORIG/." "$BAUM_KOPIE/" || { echo "SKIP: Baum nicht kopierbar"; echo "Ergebnis: 0 PASS, 0 FAIL"; exit 0; }
export LYU_BAUM="$BAUM_KOPIE"
ZIEL="$BAUM_KOPIE/std/process_ext.lyu"
SICHER="$TMP/original.lyu"
cp "$ZIEL" "$SICHER"

# --- 1. der unveraenderte Baum besteht -----------------------------------
if bash "$PRUEF" x86_64 > "$TMP/sauber.txt" 2>&1; then
  ok "unveraenderter Baum besteht (rc=0)"
else
  no "unveraenderter Baum" "rc != 0"
  # Die ganze Ausgabe, nicht zwei Zeilen: der Grund stand im parallelen Lauf
  # in der Mitte und war mit `tail -2` nicht zu sehen.
  sed 's/^/    /' "$TMP/sauber.txt"
fi
if grep -q 'Inhalt:.*tragen jeden exportierten Namen' "$TMP/sauber.txt"; then
  ok "die Pruefung berichtet ueber den INHALT, nicht nur die Anzahl"
else
  no "Inhaltsbericht fehlt" "$(tail -1 "$TMP/sauber.txt")"
fi

# --- 2. eine stale Datei wird gefunden -----------------------------------
# Hergestellt wird der Fall, statt auf ihn zu warten: ein Vorkompilat, dem
# ein exportierter Name der Quelle fehlt. Genommen wird der LETZTE `pub fn`
# der Quelle -- sein Name steht sicher im .lyu, und ihn herauszuschneiden
# macht die Datei zu genau dem, was ausgeliefert wurde.
NAME="$(grep -oE '^[[:space:]]*pub fn[[:space:]]+[A-Za-z_][A-Za-z0-9_]*' "$QUELLE" \
        | awk '{print $3}' | tail -1)"
if [ -z "$NAME" ]; then
  no "Vorbereitung" "kein 'pub fn' in $QUELLE gefunden — Test misst nichts"
else
  # Den Namen im .lyu unkenntlich machen, Laenge unveraendert: so faellt der
  # Name aus der Erhebung, ohne dass die Datei kuerzer wird.
  python3 -I -c '
import sys
p, name = sys.argv[1], sys.argv[2].encode()
d = bytearray(open(p, "rb").read())
n = d.count(name)
if n == 0:
    sys.exit("Name nicht im .lyu — Test misst nichts")
d = bytes(d).replace(name, b"Z" * len(name))
open(p, "wb").write(d)
' "$ZIEL" "$NAME" > "$TMP/mach.txt" 2>&1
  if [ -s "$TMP/mach.txt" ]; then
    no "Vorbereitung" "$(cat "$TMP/mach.txt")"
  elif bash "$PRUEF" x86_64 > "$TMP/stale.txt" 2>&1; then
    no "stale Vorkompilat wird gefunden" "die Pruefung bestand trotz fehlendem '$NAME'"
  else
    if grep -q "process_ext" "$TMP/stale.txt" && grep -q "$NAME" "$TMP/stale.txt"; then
      ok "stale Vorkompilat gefunden, Datei und fehlender Name genannt ($NAME)"
    else
      no "Meldung unbrauchbar" "nennt Datei oder Name nicht: $(grep -m1 FEHLER "$TMP/stale.txt")"
    fi
  fi
fi

# --- 3. die Kopie steht hinterher wie vorher, das ORIGINAL war nie beruehrt --
cp "$SICHER" "$ZIEL"
if cmp -s "$SICHER" "$ZIEL" && bash "$PRUEF" x86_64 > /dev/null 2>&1; then
  ok "die wiederhergestellte Kopie besteht den Pruefer"
else
  no "Aufraeumen" "die Kopie ist nach dem Test nicht wie vorher"
fi
# Und die Zusicherung, um die es bei der Kopie geht: das eingecheckte Original
# hat sich nicht geaendert. Ohne diese Pruefung koennte der Test wieder auf das
# Original rutschen, ohne dass es auffaellt.
if cmp -s "$BAUM_ORIG/std/process_ext.lyu" "$SICHER"; then
  ok "das eingecheckte Original wurde nie veraendert -- kein paralleler Test sieht einen kaputten Baum"
else
  no "das Original wurde angefasst" "dieser Test darf nur auf der Kopie arbeiten"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
