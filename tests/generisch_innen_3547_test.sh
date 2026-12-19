#!/usr/bin/env bash
# tests/generisch_innen_3547_test.sh -- #3547: "innere Funktion" in einer generischen Funktion.
# Gemessen wird die WIRKUNG auf beiden Seiten:
#   1. generische Funktion VOR einer generischen Klasse mit Methode: uebersetzt, Ausgabe "1 2 "
#      (vorher brach der x86-Codegen mit "innere Funktion ..." ab);
#   2. eine echte innere Funktion in einer generischen Funktion: kein Erzeugnis, kein stiller Erfolg.
#      Der Abbruch ist der Stand von #2134, nicht Gegenstand von #3547. Wird die Stelle
#      unterstuetzt, ist dieser Fall neu zu fassen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/reihenfolge.lyx" <<'LYX'
unit main;
fn id<T>(a: T): T { return a; }
type Box<T> = class { v: T; fn hol(): T { return id<T>(self.v); } };
fn main(): int64 { PrintInt(id<int64>(1)); PrintStr(" "); var b: Box<int64> := new Box<int64>(); b.v := 2; PrintInt(b.hol()); PrintStr(" "); return 0; }
LYX

cat > "$TMP/innen.lyx" <<'LYX'
unit main;
fn aussen<T>(a: T): T {
  fn innen(x: int64): int64 { return x + 1; }
  return a;
}
fn main(): int64 { PrintInt(aussen<int64>(1)); return 0; }
LYX

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/reihenfolge.lyx" -o "$TMP/r.bin" >"$TMP/r.log" 2>&1) \
   && [ "$(timeout 20 "$TMP/r.bin")" = "1 2 " ]; then
  ok "generische Funktion vor generischer Klasse: Ausgabe 1 2"
else
  no "generische Funktion vor generischer Klasse: $(grep -m1 -i 'error' "$TMP/r.log")"
fi

rm -f "$TMP/i.bin"
if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/innen.lyx" -o "$TMP/i.bin" >"$TMP/i.log" 2>&1); then
  no "innere Funktion in generischer Funktion wurde still uebersetzt"
elif [ -e "$TMP/i.bin" ]; then
  no "innere Funktion: Abbruch, aber Erzeugnis trotzdem vorhanden"
else
  ok "innere Funktion in generischer Funktion: laut abgewiesen"
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
