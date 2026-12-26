#!/usr/bin/env bash
# tests/num_doku_3662_test.sh — #3662: die Beispiele aus docs/num-praezision.md
# uebersetzen und liefern die beschriebenen Werte. Ein Block mit NUM-Code muss
# mit diesem Code abgewiesen werden. Dazu die Vertragspruefung des Messgeschirrs.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
DOC="$ROOT/docs/num-praezision.md"
awk -v d="$TMP" '/^<!-- beispiel: /{n=$3; c=$4; if (c=="-->") c=""; print n" "c > (d"/liste"); next}
  /^```lyx$/ && n {f=1; next} /^```$/ && f {f=0; n=""; next} f {print > (d"/"n)}' "$DOC"
[ "$(wc -l < "$TMP/liste")" = 3 ] && ok "drei Beispiele" || no "Beispiele" "$(cat "$TMP/liste")"
while read -r datei code; do
  if [ -z "$code" ]; then
    "$LYXC" "$TMP/$datei" --std-path="$ROOT" -o "$TMP/a" > "$TMP/log" 2>&1 || { no "$datei" "$(grep -i error "$TMP/log")"; continue; }
    out=$("$TMP/a"); soll=$(awk -v n="$datei" '$0 ~ "^<!-- beispiel: "n {s=1} s && /^Ausgabe: `/ {split($0, t, "`"); print t[2]; exit}' "$DOC")
    [ "$out" = "$soll" ] && ok "$datei liefert $soll" || no "$datei" "'$out' statt '$soll'"
  else
    ! "$LYXC" "$TMP/$datei" --std-path="$ROOT" -o "$TMP/b" > "$TMP/log" 2>&1 && grep -q "$code" "$TMP/log" && ok "$datei: $code" || no "$datei" "$(head -5 "$TMP/log")"
  fi
done < "$TMP/liste"
# Kommandozeilenbeispiele: alle drei Profile werden angenommen.
sed '/^@numeric/d' "$TMP/sensor.lyx" > "$TMP/cli.lyx"
while read -r zeile; do
  zeile="${zeile% --std-path=*}"
  "$LYXC" "$TMP/cli.lyx" --std-path="$ROOT" -o "$TMP/c" ${zeile#lyxc sensor.lyx } > "$TMP/log" 2>&1 && out=$("$TMP/c") && soll=99.900000 || { no "$zeile" "$(grep -i error "$TMP/log")"; continue; }
  [ "$out" = "$soll" ] && ok "$zeile: $out" || no "$zeile" "'$out' statt '$soll'"
done < <(grep '^lyxc sensor.lyx --numeric' "$DOC")
echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
