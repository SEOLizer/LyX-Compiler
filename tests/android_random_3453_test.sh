#!/usr/bin/env bash
# tests/android_random_3453_test.sh -- #3453: AndroidRandomInt64 lieferte immer 0.
#
# Ursache: AndroidRandomBytes((slot as int64) as pchar, 8) uebergab den WERT
# von slot (0) als Pufferadresse. Der Lesevorgang scheiterte, die Funktion gab
# 0 zurueck. Die Wirkung: jeder Schluessel, Token oder Seed aus dieser Quelle
# war die Konstante 0, ohne Fehlermeldung.
#
# Gemessen am Erzeugnis auf x86-64-Linux (das Android-Ziel selbst ist hier
# nicht ausfuehrbar; AndroidRandomBytes liest /dev/urandom, das es auf Linux
# ebenso gibt). Sollwert: 8 Aufrufe ergeben nicht alle 0 und nicht alle gleich.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/r.lyx" <<'EOF'
import std.io;
import std.android.random;
pub fn main(argc: int64, argv: pchar): int64 {
  var i: int64 := 0;
  var nullen: int64 := 0;
  var gleich: int64 := 0;
  var erster: int64 := AndroidRandomInt64();
  while (i < 8) {
    var v: int64 := AndroidRandomInt64();
    if (v == 0) { nullen += 1; }
    if (v == erster) { gleich += 1; }
    i += 1;
  }
  PrintStr("nullen="c); PrintInt(nullen);
  PrintStr(" gleich="c); PrintInt(gleich);
  PrintStr("\n"c);
  return 0;
}
EOF

if ! "$LYXC" --std-path=. "$TMP/r.lyx" -o "$TMP/r" > "$TMP/r.log" 2>&1; then
  nok "uebersetzt nicht -- $(grep -m1 -i error "$TMP/r.log")"
else
  OUT="$(timeout 10 "$TMP/r")"
  # erwartet: nicht alle 0 (nullen < 8), nicht alle gleich (gleich < 8)
  NULLEN="$(echo "$OUT" | sed -n 's/^nullen=\([0-9-]*\).*/\1/p')"
  GLEICH="$(echo "$OUT" | sed -n 's/.*gleich=\([0-9-]*\).*/\1/p')"
  if [ -n "$NULLEN" ] && [ "$NULLEN" -lt 8 ]; then
    ok "#3453: nicht alle Aufrufe liefern 0 (nullen=$NULLEN von 8)"
  else
    nok "#3453: Aufrufe liefern 0 (Ausgabe: $OUT)"
  fi
  if [ -n "$GLEICH" ] && [ "$GLEICH" -lt 8 ]; then
    ok "#3453: Werte sind nicht alle gleich (gleich=$GLEICH von 8)"
  else
    nok "#3453: alle Werte gleich (Ausgabe: $OUT)"
  fi
fi

# #3491: Fehlschlag (ulimit -n 3: open() scheitert) liefert keinen stillen Wert 0.
cat > "$TMP/f.lyx" <<'EOF'
import std.io;
import std.android.random;
import std.result;
pub fn main(argc: int64, argv: pchar): int64 {
  var r: ResultInt64 := AndroidRandomTryInt64();
  if (r.success) { PrintStr("try=true "c); } else { PrintStr("try=false "c); }
  PrintInt(r.value);
  PrintStr("\n"c);
  var v: int64 := AndroidRandomInt64();
  PrintStr("WEITER\n"c);
  return 0;
}
EOF
if ! "$LYXC" --std-path=. "$TMP/f.lyx" -o "$TMP/f" > "$TMP/f.log" 2>&1; then
  nok "uebersetzt nicht -- $(grep -m1 -i error "$TMP/f.log")"
else
  OUT="$( (ulimit -c 0; timeout 10 bash -c 'ulimit -n 3; exec "$1"' _ "$TMP/f") 2>&1 )"; RC=$?
  if grep -q "try=false 0" <<<"$OUT"; then ok "#3491: Try meldet den Fehlschlag"; else nok "#3491: Try (rc=$RC: $OUT)"; fi
  if [ "$RC" -ne 0 ] && grep -q "nicht lesbar" <<<"$OUT" && ! grep -q WEITER <<<"$OUT"; then
    ok "#3491: AndroidRandomInt64 bricht ab (rc=$RC)"
  else
    nok "#3491: AndroidRandomInt64 lief weiter (rc=$RC: $OUT)"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
