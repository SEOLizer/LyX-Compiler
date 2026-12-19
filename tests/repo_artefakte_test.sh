#!/usr/bin/env bash
# tests/repo_artefakte_test.sh — #2953.
#
# Prueft, dass kein Build-Ausgabebaum unter Versionskontrolle steht.
#
# Anlass: `jetbrains-aurum-plugin/build/` war mit 1959 Dateien getrackt — 34 %
# aller Dateien des Repos, 15 MB, davon 1670 Dateien Sandbox-Inhalt einer
# IntelliJ-IDEA-Ultimate-Installation (Fremdinhalt ohne Lizenznachweis, in
# einem Repo unter proprietaerer Lizenz). `.gitignore` listete den Pfad
# bereits; Ignore-Regeln entfernen aber nichts, was schon im Index steht —
# konfiguriert, aber nicht durchgesetzt. Genau diese Luecke prueft der Test:
# NICHT, dass die Regel in `.gitignore` steht, sondern dass die Dateien
# wirklich nicht getrackt sind.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0

# Pfade, die ein Build-Ergebnis enthalten und deshalb nie getrackt sein duerfen.
MUSTER="jetbrains-aurum-plugin/build/
jetbrains-aurum-plugin/.gradle/
jetbrains-aurum-plugin/.intellijPlatform/
build/test-logs/"

while IFS= read -r m; do
  [ -n "$m" ] || continue
  n="$(git ls-files -- "$m" | wc -l)"
  if [ "$n" -eq 0 ]; then
    echo "PASS $m ist nicht getrackt"
    PASS=$((PASS+1))
  else
    echo "FAIL $m: $n getrackte Dateien -- mit 'git rm -r --cached <pfad>' aus dem Index nehmen"
    FAIL=$((FAIL+1))
  fi
done <<< "$MUSTER"

# Gegenseite: die Ignore-Regel muss greifen, sonst kommen sie beim naechsten
# Bau als unversionierte Aenderungen zurueck und jemand checkt sie wieder ein.
for m in jetbrains-aurum-plugin/build/ jetbrains-aurum-plugin/.gradle/; do
  if git check-ignore --no-index -q "${m}x"; then
    echo "PASS $m faengt .gitignore ab"
    PASS=$((PASS+1))
  else
    echo "FAIL $m steht in keiner Ignore-Regel"
    FAIL=$((FAIL+1))
  fi
done

# Die Quellen des Plugins bleiben ausdruecklich getrackt -- der Test darf nicht
# dadurch gruen werden, dass das Plugin ganz verschwindet.
KT="$(git ls-files 'jetbrains-aurum-plugin/src/**' | wc -l)"
if [ "$KT" -gt 0 ]; then
  echo "PASS die Plugin-Quellen sind weiter getrackt ($KT Dateien)"
  PASS=$((PASS+1))
else
  echo "FAIL die Plugin-Quellen sind verschwunden -- entfernt wurde zu viel"
  FAIL=$((FAIL+1))
fi

# Was .gitignore ausschliesst, darf nicht trotzdem im Index stehen (Protokolle,
# Testbinaerdateien, Mediendateien). .claude/ ist bewusst per -f eingecheckt.
n="$(git ls-files -ci --exclude-per-directory=.gitignore -- . ':!.claude')"
if [ -z "$n" ]; then
  echo "PASS keine ignorierte Datei ist getrackt"
  PASS=$((PASS+1))
else
  echo "FAIL getrackt trotz Ignore-Regel:"; echo "$n"
  FAIL=$((FAIL+1))
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
