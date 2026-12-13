#!/usr/bin/env bash
# #3062: Pretty-Print von std.svg -- Einrueckung in <defs>, Hex-Schreibweise,
# ueberzaehliges Leerzeichen im transform-Attribut.
#
# Die drei Punkte treffen nicht die Gueltigkeit (jedes Erzeugnis war schon
# vorher wohlgeformt), sondern genau den Zweck von SvgSetPrettyPrint und die
# Vergleichbarkeit zweier erzeugter Dateien. Gemessen wird deshalb der TEXT der
# Ausgabe, Zeile fuer Zeile -- und zusaetzlich, dass sie wohlgeformt bleibt.
#
# Ursache des ersten Punktes war nicht ein Rechenfehler, sondern eine zweite
# Mechanik: _svgIndent zaehlte SVG_DEPTH, _defsIndent schrieb vier Leerzeichen
# fest und kannte keine Schachtelung. Kinder eines <symbol> standen dadurch
# links von ihrem eigenen Elterntag.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

echo "--- std.svg Pretty-Print (#3062) ---"

cat > "$TMP/p.lyx" <<'EOF'
unit main;
import std.io;
import std.svg;
fn main(): int64 {
  var d: int64 := SvgNew(200.0, 200.0);
  SvgSetPrettyPrint(d, 1);
  // Verschachtelte Definitionen: Kinder muessen EINE Stufe tiefer stehen
  // als ihr Elterntag, nicht zwei Stufen weiter links.
  var sym: int64 := SvgSymbolBegin(d, "stern"c, 20.0, 20.0);
  SvgSetFillHex(d, "#0000FF"c);
  SvgCircle(d, 10.0, 10.0, 8.0);
  SvgApply(d);
  SvgSymbolEnd(d);
  var cp: int64 := SvgClipPathBegin(d, "schnitt"c);
  SvgRect(d, 0.0, 0.0, 50.0, 50.0);
  SvgApply(d);
  SvgClipPathEnd(d);
  // Hex durchgereicht (gross geschrieben) neben selbst formatiertem Hex,
  // und drei Transformationen hintereinander.
  SvgSetFillHex(d, "#FF0000"c);
  SvgTranslate(d, 100.0, 50.0);
  SvgRotate(d, 45.0);
  SvgScale(d, 2.0, 2.0);
  SvgRect(d, 0.0, 0.0, 20.0, 20.0);
  SvgApply(d);
  // Selbst formatierter Weg -- war schon immer klein.
  SvgSetStroke(d, 1.0, 0.0, 0.0);
  SvgLine(d, 0.0, 0.0, 10.0, 10.0);
  SvgApply(d);
  // Nicht-Farben duerfen NICHT kleingeschrieben werden (IDs sind
  // gross/klein verschieden).
  SvgSetFillHex(d, "url(#Grad1)"c);
  SvgRect(d, 5.0, 5.0, 5.0, 5.0);
  SvgApply(d);
  PrintStr(SvgToString(d));
  return 0;
}
EOF

if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" >"$TMP/p.log" 2>&1); then
  nok "Pruefprogramm uebersetzt" "$(tail -3 "$TMP/p.log")"
  echo "PASS: $PASS  FAIL: $FAIL"; exit 1
fi
(ulimit -v 4000000; "$TMP/p") > "$TMP/out.svg" 2>"$TMP/err"

# ── Einrueckung ─────────────────────────────────────────────────────────────
# Gemessen wird die Zahl der fuehrenden Leerzeichen, nicht nur "steht da".
tiefe() { sed -n "s/^\( *\)<$1.*/\1/p" "$TMP/out.svg" | head -1 | awk '{print length}'; }

for paar in "defs:2" "symbol:4" "circle:6" "clipPath:4" "rect:6"; do
  tag="${paar%%:*}"; soll="${paar##*:}"
  ist="$(tiefe "$tag")"
  [ "${ist:-leer}" = "$soll" ] \
    && ok "Einrueckung: <$tag> steht auf $soll Leerzeichen" \
    || nok "Einrueckung: <$tag> steht auf $soll Leerzeichen" "gemessen: ${ist:-nicht gefunden}"
done
# Das schliessende Tag gehoert auf die Hoehe des oeffnenden.
zu="$(sed -n 's/^\( *\)<\/symbol>.*/\1/p' "$TMP/out.svg" | head -1 | awk '{print length}')"
[ "${zu:-leer}" = "4" ] \
  && ok "Einrueckung: </symbol> steht auf derselben Hoehe wie <symbol>" \
  || nok "Einrueckung: </symbol> auf Hoehe 4" "gemessen: ${zu:-nicht gefunden}"

# ── Hex-Schreibweise ────────────────────────────────────────────────────────
if grep -qE '(fill|stroke)="#[0-9A-F]{3,8}"' "$TMP/out.svg"; then
  nok "keine GROSS geschriebene Hex-Farbe in der Ausgabe" \
      "$(grep -oE '(fill|stroke)="#[0-9A-F]{3,8}"' "$TMP/out.svg" | tr '\n' ' ')"
else
  ok "keine GROSS geschriebene Hex-Farbe in der Ausgabe"
fi
grep -q 'fill="#0000ff"' "$TMP/out.svg" \
  && ok "durchgereichtes #0000FF erscheint klein" \
  || nok "durchgereichtes #0000FF erscheint klein" "$(grep -o 'fill="#[0-9a-fA-F]*"' "$TMP/out.svg" | head -2 | tr '\n' ' ')"
grep -q 'stroke="#ff0000"' "$TMP/out.svg" \
  && ok "selbst formatiertes Rot bleibt klein (der Weg, der schon stimmte)" \
  || nok "selbst formatiertes Rot bleibt klein" "$(grep -o 'stroke="[^\"]*"' "$TMP/out.svg" | head -2 | tr '\n' ' ')"
# GEGENSEITE: was keine Hex-Farbe ist, bleibt unangetastet.
grep -q 'fill="url(#Grad1)"' "$TMP/out.svg" \
  && ok "Gegenseite: url(#Grad1) behaelt seine Schreibweise" \
  || nok "Gegenseite: url(#Grad1) behaelt seine Schreibweise" "$(grep -o 'fill="url([^\"]*"' "$TMP/out.svg" | head -1)"

# ── transform ───────────────────────────────────────────────────────────────
if grep -q 'transform="[^"]* "' "$TMP/out.svg"; then
  nok "kein Leerzeichen am Ende von transform" "$(grep -o 'transform="[^\"]*"' "$TMP/out.svg" | head -1)"
else
  ok "kein Leerzeichen am Ende von transform"
fi
# Die Teile muessen weiterhin durch GENAU EIN Leerzeichen getrennt sein --
# ein Test, der nur das Ende prueft, waere auch von "alle Leerzeichen weg"
# erfuellt.
grep -q 'transform="translate(100 50) rotate(45) scale(2 2)"' "$TMP/out.svg" \
  && ok "transform traegt alle drei Teile, durch je ein Leerzeichen getrennt" \
  || nok "transform traegt alle drei Teile, je ein Leerzeichen" "$(grep -o 'transform="[^\"]*"' "$TMP/out.svg" | head -1)"

# ── Das Erzeugnis bleibt gueltig ────────────────────────────────────────────
if command -v xmllint >/dev/null 2>&1; then
  xmllint --noout "$TMP/out.svg" 2>"$TMP/xml.err" \
    && ok "die Ausgabe ist wohlgeformtes XML" \
    || nok "die Ausgabe ist wohlgeformtes XML" "$(head -2 "$TMP/xml.err")"
else
  echo "SKIP xmllint fehlt -- Gueltigkeit nicht geprueft"   # #1933
fi

# ── Ohne Pretty-Print darf keine Einrueckung entstehen ──────────────────────
sed 's/SvgSetPrettyPrint(d, 1)/SvgSetPrettyPrint(d, 0)/' "$TMP/p.lyx" > "$TMP/q.lyx"
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/q.lyx" -o "$TMP/q" >"$TMP/q.log" 2>&1); then
  (ulimit -v 4000000; "$TMP/q") > "$TMP/flach.svg" 2>&1
  # Geprueft werden die FORMELEMENTE. Der Rahmen (<defs>/</defs> auf zwei
  # Leerzeichen und die Zeilenumbrueche der Grundstruktur) steht unabhaengig
  # vom Schalter fest im Serialisierer -- das war schon vor #3062 so, gegen
  # origin/develop nachgemessen, und bleibt hier absichtlich unangetastet:
  # tests/svg_ausgabe_test.sh baut auf dieser Form auf.
  if grep -qE '^ +<(circle|rect|line|ellipse|path|polygon|polyline|symbol|clipPath)' "$TMP/flach.svg"; then
    nok "Gegenseite: ohne Pretty-Print werden die Formelemente NICHT eingerueckt" \
        "$(grep -nE '^ +<(circle|rect|line|symbol|clipPath)' "$TMP/flach.svg" | head -1)"
  else
    ok "Gegenseite: ohne Pretty-Print werden die Formelemente NICHT eingerueckt"
  fi
  grep -q 'transform="translate(100 50) rotate(45) scale(2 2)"' "$TMP/flach.svg" \
    && ok "Gegenseite: transform stimmt auch ohne Pretty-Print" \
    || nok "Gegenseite: transform stimmt auch ohne Pretty-Print" "$(grep -o 'transform="[^\"]*"' "$TMP/flach.svg" | head -1)"
else
  nok "Pruefprogramm ohne Pretty-Print uebersetzt" "$(tail -2 "$TMP/q.log")"
fi

echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
