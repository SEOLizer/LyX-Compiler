#!/usr/bin/env bash
# tests/lambda_struct_3603_test.sh — #3603: ein Lambda mit Struct-Rueckgabe
# (`var g: fn(int64): P := fn(x: int64): P { ... }`). Sema wies es ab, weil der
# `return` gegen den Rueckgabetyp der UMGEBENDEN Funktion geprueft wurde (int64).
# Jetzt gilt der Rueckgabetyp des Lambdas. Gemessen wird die WIRKUNG:
#   * arm64 (Gegenmessung auf dem gemeinsamen IR-Weg, qemu): der Aufruf liefert 12;
#   * x86-64: das Lambda ist noch nicht umgesetzt -- der Bau weist es LAUT ab (rc != 0,
#     Meldung mit #3603), statt einen Zeiger als Struct zu liefern. Sobald x86 den
#     Rueckgabeplatz traegt, wird dieser Teil auf 12 umgestellt.
# Beide Seiten: der Ablehnungsfall ist nur der x86-Fall; ein Lambda mit int64-Rueckgabe in
# derselben Umgebung uebersetzt und liefert auf x86 seinen Wert (Gegenprobe).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/lam.lyx" <<'E'
unit main;
type P = struct { x: int64; y: int64; };
fn main(): int64 {
  var g: fn(int64): P := fn(x: int64): P { var p: P; p.x := x; p.y := x * 2; return p; };
  var r: P := g(4); PrintInt(r.x + r.y); return 0;
}
E
cat > "$TMP/ganz.lyx" <<'E'
unit main;
fn main(): int64 {
  var h: fn(int64): int64 := fn(x: int64): int64 { return x + 1; };
  PrintInt(h(4)); return 0;
}
E

"$LYXC" --std-path="$ROOT" "$TMP/lam.lyx" -o "$TMP/x86" >"$TMP/x86.log" 2>&1; rc=$?
if [ "$rc" != 0 ] && grep -q "Lambda mit Struct-Rueckgabe ist noch nicht umgesetzt (#3603)" "$TMP/x86.log"; then
  ok "x86-64: Lambda mit Struct-Rueckgabe wird laut abgewiesen (rc $rc)"
else
  bad "x86-64: Lambda mit Struct-Rueckgabe: rc=$rc, Log: $(head -c 200 "$TMP/x86.log")"
fi

"$LYXC" --std-path="$ROOT" "$TMP/ganz.lyx" -o "$TMP/x86g" >"$TMP/x86g.log" 2>&1
if [ "$?" = 0 ] && [ "$("$TMP/x86g" 2>/dev/null)" = "5" ]; then
  ok "x86-64 Gegenprobe: Lambda mit int64-Rueckgabe liefert 5"
else
  bad "x86-64 Gegenprobe: Lambda mit int64-Rueckgabe"
fi

if [ -n "$QEMU_ARM64" ]; then
  "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/lam.lyx" -o "$TMP/arm" >"$TMP/arm.log" 2>&1
  out="$(cd "$TMP" && "$QEMU_ARM64" ./arm 2>/dev/null)"
  if [ "$out" = "12" ]; then ok "arm64 (qemu): Lambda mit Struct-Rueckgabe liefert 12"
  else bad "arm64 (qemu): Ausgabe '$out' statt 12"; fi
else
  bad "arm64: qemu-aarch64 fehlt -- der Lauf ist kein Nachweis"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
