#!/usr/bin/env bash
# tests/ktd_skill_test.sh — Skill technical-documentation: KTD-Pruefer, Regelquelle, Vorlagen.
#
# Faehrt .claude/skills/technical-documentation/tests/test_ktd_skill.py unter
# ulimit -v (neuer Code beim ersten Lauf, siehe CLAUDE.md). Der Pruefer ist ein
# Werkzeug fuer Dokumentation, kein Produktcode (docs/sprachen-und-toolchain.md).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILL="$ROOT/.claude/skills/technical-documentation"
[ -f "$SKILL/tests/test_ktd_skill.py" ] || { echo "FAIL Skill fehlt: $SKILL"; exit 1; }
ulimit -v 4000000
out="$(cd "$SKILL" && python3 -I -W ignore tests/test_ktd_skill.py 2>&1)"
rc=$?
echo "$out" | tail -n 15
if [ "$rc" -eq 0 ]; then
  echo "PASS KTD-Pruefer und Skill-Paket"
  echo
  echo "--- 1 PASS, 0 FAIL"
  exit 0
fi
echo
echo "--- 0 PASS, 1 FAIL"
exit 1
