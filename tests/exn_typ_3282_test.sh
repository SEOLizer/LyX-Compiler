#!/usr/bin/env bash
# tests/exn_typ_3282_test.sh — #3282: typisierte Ausnahmen (#2835), Struct-Nutzlast.
#
# (1) Typkennung: zwei Struct-Namen mit gleichem 30-Bit-Hash (FMvKXsh und
#     FicYGLi, per Suche gefunden) wuerden einander die Klausel wegnehmen. Der
#     Uebersetzer weist sie laut ab; zwei Namen ohne Kollision gehen durch.
# (2) Leck je Wurf: 3 Mio. Wuerfe eines 64-Byte-Structs unter ulimit -v 150 MB.
#     Vorher kam die Nutzlast aus dem Bump-Bereich (nie freigegeben, ~200 MB);
#     jetzt aus einem festen Puffer, den der Fang in seinen Rahmen uebernimmt.
#     Gemessen wird der Wert (Summe), der den ganzen Lauf voraussetzt.
# (3) Wertsemantik des Fangs: ein zweiter Wurf DERSELBEN Stelle im catch-Rumpf
#     darf die Fangvariable des ersten nicht veraendern.
# Nur x86_64: der IR-Weg (arm64/riscv) legt die Nutzlast weiter in der Arena ab.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

uebersetze() { ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" "$1" -o "$2" ) >"$2.log" 2>&1; }

# ── (1) Kollision laut, Gegenseite: andere Namen gehen ──────────────────────
for paar in "FMvKXsh FicYGLi laut" "FMvKXsh FicYGLj ok"; do
  set -- $paar
  cat > "$TMP/k.lyx" <<EOF
type $1 = struct { x: int64; };
type $2 = struct { y: int64; };
fn main(): int64 {
  var a: $1; a.x := 1;
  var r: int64 := 0;
  try { throw a; } catch (e: $1) { r := e.x; } catch (f: $2) { r := 100 + f.y; }
  PrintLn(StrFromInt(r));
  return 0;
}
EOF
  rm -f "$TMP/k"
  if [ "$3" = laut ]; then
    if uebersetze k.lyx "$TMP/k"; then nok "(1) $1/$2: gleiche Typkennung uebersetzt, statt abzuweisen"
    elif grep -q '#3282' "$TMP/k.log" && [ ! -e "$TMP/k" ]; then ok "(1) $1/$2: gleiche Typkennung laut abgewiesen"
    else nok "(1) $1/$2: abgewiesen, aber ohne #3282: $(head -c 200 "$TMP/k.log")"; fi
  else
    if uebersetze k.lyx "$TMP/k" && [ "$("$TMP/k")" = "1" ]; then ok "(1) $1/$2: verschiedene Kennungen gehen durch (Wert 1)"
    else nok "(1) $1/$2: sollte uebersetzen und 1 liefern: $(head -c 200 "$TMP/k.log")"; fi
  fi
done

# ── (2) Leck je Wurf ─────────────────────────────────────────────────────────
cat > "$TMP/leck.lyx" <<'EOF'
type Fehler = struct { code: int64; a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; };
fn wirf(i: int64) {
  var x: Fehler;
  x.code := i; x.g := i * 2;
  throw x;
}
fn main(): int64 {
  var summe: int64 := 0;
  for i := 1 to 3000000 {
    try { wirf(i); } catch (e: Fehler) { summe := summe + e.code + e.g; }
  }
  PrintLn(StrFromInt(summe));
  return 0;
}
EOF
rm -f "$TMP/leck"
if uebersetze leck.lyx "$TMP/leck"; then
  aus="$( ( ulimit -v 150000; "$TMP/leck" ) 2>&1 )"; rc=$?
  if [ "$aus" = "13500004500000" ] && [ "$rc" = 0 ]; then ok "(2) 3 Mio. Struct-Wuerfe unter 150 MB: Summe $aus"
  else nok "(2) 3 Mio. Struct-Wuerfe: [$aus] rc=$rc statt [13500004500000] rc=0"; fi
else nok "(2) uebersetzt nicht: $(head -c 200 "$TMP/leck.log")"; fi

# ── (3) Fangvariable ist eine Kopie ──────────────────────────────────────────
cat > "$TMP/kopie.lyx" <<'EOF'
type P = struct { x: int64; y: int64; };
fn wirf(a: int64, b: int64) { var p: P; p.x := a; p.y := b; throw p; }
fn main(): int64 {
  try { wirf(3, 4); }
  catch (e: P) {
    try { wirf(70, 80); } catch (f: P) { PrintLn(StrFromInt(f.x + f.y)); }
    PrintLn(StrFromInt(e.x * 10 + e.y));
  }
  return 0;
}
EOF
rm -f "$TMP/kopie"
if uebersetze kopie.lyx "$TMP/kopie"; then
  aus="$("$TMP/kopie" 2>&1 | tr '\n' '|')"
  if [ "$aus" = "150|34|" ]; then ok "(3) zweiter Wurf derselben Stelle im catch-Rumpf laesst e unberuehrt: [$aus]"
  else nok "(3) [$aus] statt [150|34|]"; fi
else nok "(3) uebersetzt nicht: $(head -c 200 "$TMP/kopie.log")"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
