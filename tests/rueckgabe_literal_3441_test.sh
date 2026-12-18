#!/usr/bin/env bash
# tests/rueckgabe_literal_3441_test.sh -- #3441 (Rest von #3430-#3435): x86-64 gab das
# Array-Literal auf dem Stapel zurueck. Der Rahmen ist nach dem Ruecksprung tot; ein
# Aufruf danach ueberschreibt die Elemente. Gemessen wird der WERT, nicht das Vorhandensein:
#   Fall 1: `return [11, 22, 33];`                    (Literal direkt)
#   Fall 2: `var a: array<int64> := [..]; return a;`  (Name verlaesst den Rahmen)
#   Fall 3: push auf das zurueckgegebene Array (Blockanfang darf nicht munmap-bar sein)
#   Fall 4: 100000 Aufrufe mit Literal-Rueckgabe -- Speicherspitze (Arena statt Seite je Aufruf)
# Fall 1/2 je auf x86-64 und arm64 (qemu-aarch64, gleicher IR-Weg, dort war es schon richtig).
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
cat > "$TMP/push.lyx" <<EOF
fn Mach(): array<int64> {
    return [11, 22, 33];
}
fn main(): int64 {
    var r: array<int64> := Mach();
    push(r, 44);
    PrintLn(len(r));
    PrintLn(r[3]);
    return 0;
}
EOF
# Speicher: 100000 Aufrufe, je ein zurueckgegebenes Paar. Ohne Arena je eine Seite (400 MB),
# mit Arena wenige MB. Die Schranke misst die Wirkung, nicht die Ausgabe.
cat > "$TMP/rss.lyx" <<EOF
fn Paar(i: int64): array<int64> {
    return [i, i + 1];
}
fn main(): int64 {
    var s: int64 := 0;
    for i := 1 to 100000 {
        var r: array<int64> := Paar(i);
        s += r[1];
    }
    PrintLn(s);
    return 0;
}
EOF
ERW_LIT="11
22
33"
ERW_SUM="66"
ERW_PUSH="4
44"

. "$ROOT/tests/lib/qemu.sh"

lauf() { # quelle ziel(x86_64|arm64) -> setzt AUS
  local q="$1" t="$2" b="$TMP/$(basename "$1" .lyx).$2"
  if ! ( cd "$TMP" && timeout 120 "$LYXC" --std-path="$ROOT" --target="$t" "$q" -o "$b" ) >"$b.log" 2>&1; then
    AUS="BAU: $(grep -m1 -i 'error\|lyxc:' "$b.log")"; return 1; fi
  if [ "$t" = arm64 ]; then AUS="$(timeout 20 "$QEMU_ARM64" "$b" 2>&1)"; else AUS="$(timeout 20 "$b" 2>&1)"; fi
}

for t in x86_64 arm64; do
  if [ "$t" = arm64 ] && [ -z "$QEMU_ARM64" ]; then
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
  if lauf "$TMP/push.lyx" "$t"; then
    if [ "$AUS" = "$ERW_PUSH" ]; then ok "$t: push auf das Ergebnis (len 4, r[3] 44)"
    else nok "$t: push auf das Ergebnis: Ausgabe '$(echo $AUS)' erwartet '4 44'"; fi
  else nok "$t: push auf das Ergebnis: $AUS"; fi
  if lauf "$TMP/arg.lyx" "$t"; then
    if [ "$AUS" = "$ERW_SUM" ]; then ok "$t: Literal als Argument (Stapel) bleibt richtig: 66"
    else nok "$t: Literal als Argument: Ausgabe '$AUS' erwartet 66"; fi
  else nok "$t: Literal als Argument: $AUS"; fi
  if [ "$t" = x86_64 ]; then
    if lauf "$TMP/rss.lyx" "$t"; then
      r="$( { /usr/bin/time -f '@@%M' "$TMP/rss.x86_64"; } 2>&1 )"
      kb="$(echo "$r" | sed -n 's/^@@//p' | tail -1)"; out="$(echo "$r" | grep -v '^@@')"
      if [ "$out" = "5000150000" ] && [ -n "$kb" ] && [ "$kb" -lt 50000 ]; then
        ok "$t: 100000 Aufrufe mit Literal-Rueckgabe: Spitze ${kb} KB (Schranke 50000 KB, vorher 400000)"
      else nok "$t: Literal-Rueckgabe in Schleife: Ausgabe '$out', Spitze ${kb} KB (Schranke 50000 KB)"; fi
    else nok "$t: Literal-Rueckgabe in Schleife: $AUS"; fi
  fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
