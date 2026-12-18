#!/usr/bin/env bash
# tests/rueckgabe_literal_3441_test.sh -- #3441 (Rest von #3430-#3435): x86-64 gab das
# Array-Literal auf dem Stapel zurueck. Der Rahmen ist nach dem Ruecksprung tot; ein
# Aufruf danach ueberschreibt die Elemente. Gemessen wird der WERT, nicht das Vorhandensein:
#   Fall 1: `return [11, 22, 33];`                    (Literal direkt)
#   Fall 2: `var a: array<int64> := [..]; return a;`  (Name verlaesst den Rahmen)
# Beide je auf x86-64 und arm64 (qemu-aarch64, gleicher IR-Weg, dort war es schon richtig).
# Gegenseite: ein Literal, das nur als Argument dient, bleibt auf dem Stapel und ist richtig.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Stoer schreibt 777 in einen eigenen Rahmenblock; ein dangling Zeiger liest dann 777.
KOPF='fn Stoer(): int64 {
    var z: [8]int64;
    z[0] := 777; z[1] := 777; z[2] := 777;
    return z[0] + z[1] + z[2];
}
'
cat > "$TMP/lit.lyx" <<EOF
${KOPF}fn Mach(): array<int64> {
    return [11, 22, 33];
}
fn main(): int64 {
    var r: array<int64> := Mach();
    var s: int64 := Stoer();
    PrintLn(r[0]); PrintLn(r[1]); PrintLn(r[2]);
    return 0;
}
EOF
cat > "$TMP/name.lyx" <<EOF
${KOPF}fn Mach(): array<int64> {
    var a: array<int64> := [11, 22, 33];
    return a;
}
fn main(): int64 {
    var r: array<int64> := Mach();
    var s: int64 := Stoer();
    PrintLn(r[0]); PrintLn(r[1]); PrintLn(r[2]);
    return 0;
}
EOF
cat > "$TMP/arg.lyx" <<EOF
fn Summe(a: array<int64>): int64 {
    return a[0] + a[1] + a[2];
}
fn main(): int64 {
    PrintLn(Summe([11, 22, 33]));
    return 0;
}
EOF
ERW_LIT="11
22
33"
ERW_SUM="66"

lauf() { # quelle ziel(x86_64|arm64) -> setzt AUS
  local q="$1" t="$2" b="$TMP/$(basename "$1" .lyx).$2"
  if ! ( cd "$TMP" && timeout 120 "$LYXC" --std-path="$ROOT" --target="$t" "$q" -o "$b" ) >"$b.log" 2>&1; then
    AUS="BAU: $(grep -m1 -i 'error\|lyxc:' "$b.log")"; return 1; fi
  if [ "$t" = arm64 ]; then AUS="$(timeout 20 qemu-aarch64 "$b" 2>&1)"; else AUS="$(timeout 20 "$b" 2>&1)"; fi
}

for t in x86_64 arm64; do
  if [ "$t" = arm64 ] && ! command -v qemu-aarch64 >/dev/null 2>&1; then
    echo "SKIP arm64: qemu-aarch64 fehlt"; continue
  fi
  if lauf "$TMP/lit.lyx" "$t"; then
    if [ "$AUS" = "$ERW_LIT" ]; then ok "$t: return [..] liefert 11 22 33 nach Stoer()"
    else nok "$t: return [..]: Ausgabe '$(echo $AUS)' erwartet '11 22 33'"; fi
  else nok "$t: return [..]: $AUS"; fi
  if lauf "$TMP/name.lyx" "$t"; then
    if [ "$AUS" = "$ERW_LIT" ]; then ok "$t: var a := [..]; return a liefert 11 22 33 nach Stoer()"
    else nok "$t: var a + return a: Ausgabe '$(echo $AUS)' erwartet '11 22 33'"; fi
  else nok "$t: var a + return a: $AUS"; fi
  if lauf "$TMP/arg.lyx" "$t"; then
    if [ "$AUS" = "$ERW_SUM" ]; then ok "$t: Literal als Argument (Stapel) bleibt richtig: 66"
    else nok "$t: Literal als Argument: Ausgabe '$AUS' erwartet 66"; fi
  else nok "$t: Literal als Argument: $AUS"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
