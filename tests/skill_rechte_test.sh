#!/usr/bin/env bash
# tests/skill_rechte_test.sh — kein Projekt-Skill erteilt per allowed-tools
# vorab Schreib- oder Ausfuehrungsrechte (#3459, #3535).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0; N=0
for f in "$ROOT"/.claude/skills/*/SKILL.md; do
  [ -f "$f" ] || continue
  N=$((N+1))
  # Frontmatter: zwischen der ersten und zweiten ---; auch die Listenform.
  werkzeuge="$(awk '/^---$/{n++; next} n==1 && /^[A-Za-z_-]+:/{an = /^allowed-tools:/} n==1 && an' "$f")"
  if grep -qE '\b(Bash|Edit|Write|NotebookEdit)\b' <<<"$werkzeuge"; then
    echo "FAIL ${f#"$ROOT"/}: $(tr '\n' ' ' <<<"$werkzeuge")"; FAIL=1
  fi
done
[ $N -gt 0 ] || { echo "FAIL kein Skill gefunden"; FAIL=1; }
[ $FAIL = 0 ] && echo "PASS $N Skills ohne vorab erteilte Schreib-/Ausfuehrungsrechte"
exit $FAIL
