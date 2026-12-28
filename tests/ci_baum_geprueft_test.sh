#!/usr/bin/env bash
# Der develop-Push-Lauf darf nur entfallen, wenn der Baum durch einen gruenen
# PR-Lauf belegt ist. Geprueft wird tools/ci_baum_geprueft.sh mit einem
# nachgestellten `gh` (kein Netz) und die Verdrahtung in ci.yml.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -r "$TMP"' EXIT
command -v jq >/dev/null || { echo "FAIL jq fehlt, nichts gemessen"; exit 1; }
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1"; F=$((F+1)); }

cat > "$TMP/gh" <<'GH'
#!/usr/bin/env bash
case "$2" in
  */commits/merge)  [ -n "${API_TOT:-}" ] && exit 1
                    echo "{\"commit\":{\"tree\":{\"sha\":\"T1\"}},\"parents\":${ELTERN}}" ;;
  */commits/prkopf) echo "{\"commit\":{\"tree\":{\"sha\":\"${PR_BAUM}\"}}}" ;;
  *"event=pull_request&status=success&head_sha=prkopf") echo "{\"total_count\":${LAEUFE}}" ;;
  *) exit 1 ;;
esac
GH
chmod +x "$TMP/gh"

fall() { # name soll eltern pr_baum laeufe [api_tot]
  ist="$(PATH="$TMP:$PATH" GITHUB_REPOSITORY=o/r ELTERN="$3" PR_BAUM="$4" LAEUFE="$5" API_TOT="${6:-}" \
         bash "$ROOT/tools/ci_baum_geprueft.sh" merge 2>/dev/null)"
  [ "$ist" = "ueberspringen=$2" ] && ok "$1" || bad "$1: '$ist' statt ueberspringen=$2"
}
zwei='[{"sha":"basis"},{"sha":"prkopf"}]'
fall "gleicher Baum und gruener PR-Lauf"   true  "$zwei" T1 1
fall "nur ein Elternteil (Squash/direkt)"  false '[{"sha":"basis"}]' T1 1
fall "Baum weicht vom PR-Stand ab"         false "$zwei" T2 1
fall "kein gruener PR-Lauf"                false "$zwei" T1 0
fall "API nicht erreichbar"                false "$zwei" T1 1 ja

CI="$ROOT/.github/workflows/ci.yml"
grep -qF "if: github.event_name == 'push' && github.ref == 'refs/heads/develop'" "$CI" \
  && ok "nur der Push auf develop darf entfallen" || bad "Vorab-Pruefung nicht auf develop-Push begrenzt"
grep -qF "if: \${{ !cancelled() && needs.vorab.outputs.ueberspringen != 'true' }}" "$CI" \
  && ok "faellt die Vorab-Pruefung aus, laufen die Tests" || bad "ein Ausfall von vorab unterdrueckt die Tests"

echo "$P PASS, $F FAIL"
[ "$F" -eq 0 ]
