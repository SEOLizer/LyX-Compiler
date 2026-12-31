#!/usr/bin/env bash
# tests/yaml_komplexschluessel_3490_test.sh -- #3490: Sammlungen als Schluessel
# kennt std.yaml nicht. Vorher lieferten die Leser still den Standardwert, jetzt
# geben ParseString/LoadFile YAML_FEHLER. Gegenseite: aehnlich aussehende,
# zulaessige Dokumente bleiben lesbar.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/y.lyx" <<'EOL'
import std.io;
import std.yaml;
fn arg(argv: int64, i: int64): pchar { return peek64(argv + i * 8) as pchar; }
fn main(argc: int64, argv: int64): int64 {
  var d: int64 := 0;
  if (argc > 2) { d := LoadFile(arg(argv, 2)); } else { d := ParseString(arg(argv, 1)); }
  if (d == YAML_FEHLER) { PrintLn("FEHLER"); return 0; }
  PrintLn(GetString(d, "z", "DEF"));
  return 0;
}
EOL
"$LYXC" --std-path="$ROOT" "$TMP/y.lyx" -o "$TMP/y" >"$TMP/y.log" 2>&1 || { echo "FAIL uebersetzt nicht"; cat "$TMP/y.log"; exit 1; }

fall() { # name, erwartet, dokument (printf-Format)
  local doc got rc
  doc="$(printf "$3")"
  got="$(ulimit -v 4000000; timeout 30 "$TMP/y" "$doc" 2>&1)"; rc=$?
  [ $rc = 0 ] && [ "$got" = "$2" ] && ok "$1" || no "$1" "rc=$rc '$got' erwartet '$2'"
}

fall "? Folge"              FEHLER '? [a, b]\n: v\nz: 3'
fall "? Abbildung (Flow)"   FEHLER '? {a: 1}\n: v\nz: 3'
fall "? Block-Folge"        FEHLER '? - a\n  - b\n: v\nz: 3'
fall "? Block-Abbildung"    FEHLER 'm:\n  ? a: 1\n  : v\nz: 3'
fall "? Folgezeile"         FEHLER '?\n  - a\n: v\nz: 3'
fall "? Block-Skalar"       FEHLER '? |\n  k\n: v\nz: 3'
fall "? mit Anker"          FEHLER '? &x [a]\n: v\nz: 3'
fall "[a]: v"               FEHLER '[a, b]: v\nz: 3'
fall "{a: 1}: v"            FEHLER '{a: 1}: v\nz: 3'
fall "im Folgeneintrag"     FEHLER 'l:\n  - [a]: v\nz: 3'
fall "im Flow-Wert"         FEHLER 'm: {[a, b]: v, c: 1}\nz: 3'
fall "im Flow-Dokument"     FEHLER '{? [a]: v, z: 1}'
fall "mehrzeiliger Flow"    FEHLER 'm: [x,\n  {[a]: v}]\nz: 3'

fall "? Skalar"             3 '? k\n: v\nz: 3'
fall "Flow-Werte"           3 'm: {a: [1, 2], b: {c: 3}}\nz: 3'
fall "IPv6-URL"             3 'u: http://[::1]:80/x\nl:\n  - [::1]:80\nz: 3'
fall "Text im Block-Skalar" 3 't: |\n  ? [a]\n  [a]: v\nz: 3'
fall "Block-Skalar im Eintrag" 3 'l:\n  - |\n    [a]: v\n  - >\n    ? [a]\nz: 3'
fall "Block-Skalar doppelt"    3 'l:\n  - - |\n      [a]: v\nz: 3'
fall "Block-Skalar Folgezeile" 3 'k:\n  |\n  [a]: v\nz: 3'
fall "danach wieder geprueft"  FEHLER 'l:\n  - |\n    x\n  - [a]: v\nz: 3'
fall "Text in Anfuehrung"   3 't: "x\n  ? [a]\n  [b]: v"\nz: 3'
fall "Anfuehrung im Key"    3 '"[a]: b": 1\n'"'"'? {x}'"'"': 2\nz: 3'
fall "Kommentar"            3 '# ? [a]\nk: v # [a]: b\nz: 3'

printf '[a]: v\n' > "$TMP/f.yaml"
got="$(timeout 30 "$TMP/y" x "$TMP/f.yaml" 2>&1)"
[ "$got" = "FEHLER" ] && ok "LoadFile weist ebenso ab" || no "LoadFile" "'$got'"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
