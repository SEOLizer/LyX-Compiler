#!/usr/bin/env bash
# tests/capability_luecken_3818_test.sh -- #3818: Luecken zwischen den Aufzaehlungen.
#   A. tools/cap_inventur.py statisch meldet nichts, und tools/cap_inventur_bekannt.txt
#      versteckt keine Luecke mehr (die Liste ist leer).
#   B. Wirkung am Erzeugnis: der Sicherheitsbericht des Compilers nennt JEDEN Namen
#      mit ID >= 31 mit seinem Namen. Vorher stand dort "unknown" (audit_cap_name kannte
#      nur 0..30) bzw. der Name fehlte ganz (seccomp kannte ki.embed/ki.graph/audio.mic nicht).
#   C. Gegenseite: ein erfundener Name wird weiter abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
python3 -I "$ROOT/tools/cap_inventur.py" statisch >"$TMP/st" 2>&1 && ok "cap_inventur statisch: keine neue Luecke" || nok "cap_inventur statisch: $(cat "$TMP/st")"
[ -z "$(grep -v '^#' "$ROOT/tools/cap_inventur_bekannt.txt" | grep -v '^$')" ] && ok "cap_inventur_bekannt.txt ist leer" || nok "bekannte Luecken stehen noch in der Liste"
NAMES=$(python3 -I - "$ROOT" <<'PY'
import re, sys
t = open(sys.argv[1] + "/src/security/capabilities.lyx", encoding="utf-8").read()
ids = {n: int(v) for n, v in re.findall(r"^pub con (CAP_\w+):\s*int64\s*:=\s*(-?\d+);", t, re.M)}
a = t.index("fn cap_nameOf")
for c, n in re.findall(r'capId == (CAP_\w+)\s*\)?\s*\{ return "([^"]+)"c;', t[a:a + 9000]):
    if ids[c] >= 31: print(n)
PY
)
[ "$(echo "$NAMES" | wc -l)" = 21 ] && ok "21 Namen mit ID >= 31 gelesen" || nok "Namenliste ($(echo "$NAMES" | wc -l))"
for n in $NAMES; do
  printf '@capabilities([%s, system.exit])\nfn main(): int64 { return 0; }\n' "$n" > "$TMP/c.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/o" 2>&1; rc=$?
  if [ $rc = 0 ] && grep -q "^  + $n " "$TMP/o" && ! grep -q "^  + unknown" "$TMP/o"; then ok "Bericht nennt $n"; else nok "Bericht nennt $n nicht (rc=$rc: $(sed -n '/Explizite/,/Runtime/p' "$TMP/o" | tr '\n' '|'))"; fi
done
printf '@capabilities([ki.erfunden, system.exit])\nfn main(): int64 { return 0; }\n' > "$TMP/c.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/o" 2>&1 && nok "erfundener Name wird uebersetzt" || ok "erfundener Name wird abgewiesen"
echo "$PASS PASS, $FAIL FAIL"; [ $FAIL = 0 ]
