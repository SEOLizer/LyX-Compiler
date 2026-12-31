#!/bin/bash
# #3618: tools/seed_holen.sh. Ohne Netz: die Quelle ist file://.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
B="$TMP/baum"; Q="$TMP/quelle"; S="$B/src/lyxc_bootstrap"
mkdir -p "$B/src" "$Q"
printf 'der seed\n' > "$TMP/echt"
SUM="$(sha256sum < "$TMP/echt" | awk '{print $1}')"
echo "$SUM  src/lyxc_bootstrap" > "$S.sha256"
holen() { LYXC_SEED_URL="file://$Q" bash "$ROOT/tools/seed_holen.sh" "$B" >"$TMP/log" 2>&1; }
reste() { ls "$B/src" | grep -v '\.sha256$' | tr '\n' ' '; }

holen && no "fehlendes Asset meldet Erfolg" || ok "fehlendes Asset bricht ab"
[ -z "$(reste)" ] && ok "  ohne Rest" || no "  Rest: $(reste)"
printf 'falsch\n' > "$Q/lyxc_bootstrap-$SUM"
holen && no "falsche Summe beim Download meldet Erfolg" || ok "falsche Summe beim Download bricht ab"
grep -q 'PRUEFSUMME FALSCH' "$TMP/log" && ok "  und sagt warum" || no "  Meldung: $(cat "$TMP/log")"
[ -z "$(reste)" ] && ok "  ohne Rest" || no "  Rest: $(reste)"
cp "$TMP/echt" "$Q/lyxc_bootstrap-$SUM"
holen && cmp -s "$S" "$TMP/echt" && [ -x "$S" ] && ok "fehlende Datei wird geladen, ausfuehrbar" || no "Laden: $(cat "$TMP/log")"
rm "$Q/lyxc_bootstrap-$SUM"
holen && ok "richtige Datei braucht keine Quelle" || no "richtige Datei: $(cat "$TMP/log")"
printf 'neu verankert\n' > "$S"
holen && no "fremde Datei meldet Erfolg" || ok "unbekannte Datei bricht ab"
[ "$(cat "$S")" = "neu verankert" ] && ok "  und bleibt unveraendert" || no "  Datei wurde ueberschrieben"

# Nach git pull: der alte, einmal eingetragene Seed wird ersetzt.
G="git -C $B -c user.name=t -c user.email=t@t"
printf 'alter seed\n' > "$S"
$G init -q
echo "$(sha256sum < "$S" | awk '{print $1}')  src/lyxc_bootstrap" > "$S.sha256"
$G add src/lyxc_bootstrap.sha256; $G commit -qm alt
echo "$SUM  src/lyxc_bootstrap" > "$S.sha256"; $G commit -qam neu
cp "$TMP/echt" "$Q/lyxc_bootstrap-$SUM"
holen && cmp -s "$S" "$TMP/echt" && ok "frueher eingetragener Seed wird ersetzt" || no "alter Seed: $(cat "$TMP/log")"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
