#!/usr/bin/env bash
# tests/yaml_zwischenschluessel_3440_test.sh — "? k" als Zwischensegment im Pfad (#3440).
#
# Gemessen wird der WERT, beide Seiten: der Block hinter der ":"-Zeile wird
# abgestiegen (a.k.b liefert den Wert), ein Skalar hinter dem ":" schliesst den
# Block aus (k.b bleibt leer). Vor dem Fix lieferte a.k.b den Standardwert (leer),
# und der Test war rot.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/y.lyx" <<'EOL'
unit tests.yaml3440;
import std.alloc;
import std.io;
import std.yaml;

fn arg(argv: int64, i: int64): pchar { return peek64(argv + i * 8) as pchar; }

fn main(argc: int64, argv: int64): int64 {
  var doc: int64 := ParseString(arg(argv, 1));
  PrintStrLn(GetString(doc, arg(argv, 2), "<leer>"c));
  return 0;
}
EOL
if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/y.lyx" -o "$TMP/y") >"$TMP/b.log" 2>&1; then
  no "Uebersetzung" "$(grep -i error "$TMP/b.log" | head -1)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

lauf() { (ulimit -v 4000000; timeout 20 "$TMP/y" "$1" "$2") 2>&1 | head -1; }
BLOCK=$'a:\n  ? k\n  :\n    b: 1\n'
[ "$(lauf "$BLOCK" a.k.b)" = 1 ] && ok "Zwischen-? k: a.k.b liefert den Wert aus dem Block" || no "a.k.b" "erhalten '$(lauf "$BLOCK" a.k.b)'"
[ "$(lauf "$BLOCK" a.k)" = "<leer>" ] && ok "Zwischen-? k: a.k ist eine Abbildung, kein Skalar (Standardwert)" || no "a.k" "erhalten '$(lauf "$BLOCK" a.k)'"
SKAL=$'? k\n: v\n  b: 1\n'
[ "$(lauf "$SKAL" k.b)" = "<leer>" ] && ok "Skalar am ':' schliesst den Block aus (k.b bleibt leer)" || no "Skalar am :" "erhalten '$(lauf "$SKAL" k.b)'"
LEAF=$'a:\n  ? k\n  : v\n  b: 2\n'
[ "$(lauf "$LEAF" a.k)" = v ] && [ "$(lauf "$LEAF" a.b)" = 2 ] && ok "Blattfall unveraendert: a.k = v, a.b = 2" || no "Blattfall" "a.k='$(lauf "$LEAF" a.k)' a.b='$(lauf "$LEAF" a.b)'"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
