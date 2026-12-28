#!/usr/bin/env bash
# tools/ci_baum_geprueft.sh <sha> — darf die CI den Push-Lauf dieses Commits
# ueberspringen? Gibt genau eine Zeile aus: ueberspringen=true|false.
#
# true nur, wenn ALLES gilt:
#   1. der Commit ist ein Merge mit zwei Eltern,
#   2. sein Baum ist identisch mit dem des zweiten Elternteils (PR-Stand),
#   3. fuer diesen PR-Stand gibt es einen ERFOLGREICHEN pull_request-Lauf.
# Jeder Zweifel (API-Fehler, Squash, Abweichung, roter Lauf) heisst false.
set -uo pipefail
sha="${1:?SHA fehlt}"
repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY fehlt}"

nein() { echo "vollstaendiger Lauf: $1" >&2; echo "ueberspringen=false"; exit 0; }

commit="$(gh api "repos/$repo/commits/$sha")" || nein "Commit $sha nicht abrufbar"
[ "$(jq '.parents | length' <<<"$commit")" = 2 ] || nein "kein Merge mit zwei Eltern"
pr_stand="$(jq -r '.parents[1].sha' <<<"$commit")"
baum="$(jq -r '.commit.tree.sha // empty' <<<"$commit")"
pr="$(gh api "repos/$repo/commits/$pr_stand")" || nein "PR-Stand $pr_stand nicht abrufbar"
pr_baum="$(jq -r '.commit.tree.sha // empty' <<<"$pr")"
[ -n "$baum" ] && [ "$baum" = "$pr_baum" ] || nein "Baum weicht vom PR-Stand ab"
laeufe="$(gh api "repos/$repo/actions/workflows/ci.yml/runs?event=pull_request&status=success&head_sha=$pr_stand")" \
  || nein "Laeufe nicht abrufbar"
anzahl="$(jq -r '.total_count // 0' <<<"$laeufe")"
[[ "$anzahl" =~ ^[1-9][0-9]*$ ]] || nein "kein gruener PR-Lauf fuer $pr_stand"

echo "Baum $baum ist durch den PR-Lauf zu $pr_stand belegt" >&2
echo "ueberspringen=true"
