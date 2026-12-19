#!/usr/bin/env bash
# tests/skill_sprachpruefung_3502_test.sh — #3502: jeder im Skill
# lyx-language-verification genannte Pfad, jedes Make-Ziel und jeder
# Schalter (NAME=wert) existiert. Gegenprobe: erfundene Namen MUESSEN auffallen.
# Ob die Befehle laufen, prueft er nicht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILL="$ROOT/.claude/skills/lyx-language-verification"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# pruefe DATEI... — meldet je fehlender Nennung eine Zeile, rc 1 bei Fund.
pruefe() {
  local rot=0 p z v
  # build/ entsteht erst durch Laeufe und wird darum nicht geprueft.
  while read -r p; do
    case "$p" in
      references/*) compgen -G "$SKILL/$p" >/dev/null || { echo "Pfad fehlt: $p"; rot=1; } ;;
      *) compgen -G "$ROOT/$p" >/dev/null || { echo "Pfad fehlt: $p"; rot=1; } ;;
    esac
  done < <(grep -ohP '(?<![A-Za-z0-9_/-])(\.claude/skills|tools|tests|src|references)/[A-Za-z0-9_./*-]*[A-Za-z0-9_*/]' "$@" | sort -u)
  while read -r z; do
    make -C "$ROOT" -n -o lyxc "$z" >/dev/null 2>&1 || { echo "Make-Ziel fehlt: $z"; rot=1; }
  done < <(grep -ohP '(?<![A-Za-z-])make +\K[a-z][a-z0-9_-]*' "$@" | sort -u)
  # GIT_CONFIG_NOSYSTEM gehoert gh (Snap), nicht diesem Baum.
  while read -r v; do
    grep -rqwF --exclude="$(basename "$0")" -e "$v" \
      "$ROOT/Makefile" "$ROOT/tools" "$ROOT/tests" || { echo "Schalter unbekannt: $v"; rot=1; }
  done < <(grep -ohP '\b[A-Z][A-Z0-9]*(_[A-Z0-9]+)+(?==)' "$@" | grep -vx GIT_CONFIG_NOSYSTEM | sort -u)
  return $rot
}

FAIL=0
if out="$(pruefe "$SKILL/SKILL.md" "$SKILL"/references/*.md)"; then
  echo "PASS alle Nennungen vorhanden"
else
  echo "FAIL Nennungen:"; echo "$out"; FAIL=1
fi

printf '%s\n' '`tools/gibt_es_nicht.sh`' 'make gibt-es-nicht' 'GIBT_ES_NICHT=1 make emi' > "$TMP/falsch.md"
out="$(pruefe "$TMP/falsch.md")"; rc=$?
if [ $rc -eq 1 ] && [ "$(grep -c . <<<"$out")" -eq 3 ]; then
  echo "PASS Gegenprobe (Pfad, Ziel, Schalter)"
else
  echo "FAIL Gegenprobe: rc=$rc"; echo "$out"; FAIL=1
fi
exit $FAIL
