#!/usr/bin/env bash
# tests/lambda_struct_3603_test.sh — #3603: ein Lambda mit Struct-Rueckgabe
# (`var g: fn(int64): P := fn(x: int64): P { ... }`, auch mit Erfassung ueber einen
# Abschluss-Local). Gemessen wird die WIRKUNG am Lauf, nicht die Ablehnung:
#   * x86-64 und arm64 (qemu): der Aufruf liefert 12 (ohne Erfassung) und 15 (mit Erfassung);
#   * Gegenprobe: ein Lambda mit int64-Rueckgabe in derselben Umgebung liefert 5 auf x86-64.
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
cat > "$TMP/lamc.lyx" <<'E'
unit main;
type P = struct { x: int64; y: int64; };
fn main(): int64 {
  var k: int64 := 3;
  var c := fn(x: int64): P { var p: P; p.x := x + k; p.y := x * 2; return p; };
  var r: P := c(4); PrintInt(r.x + r.y); return 0;
}
E
cat > "$TMP/ganz.lyx" <<'E'
unit main;
fn main(): int64 {
  var h: fn(int64): int64 := fn(x: int64): int64 { return x + 1; };
  PrintInt(h(4)); return 0;
}
E

run_x86() { # $1 = Quelle, $2 = Name
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$2" >"$TMP/$2.log" 2>&1 || { echo "BUILD-FEHLER $1: $(head -c 200 "$TMP/$2.log")"; return 1; }
  "$TMP/$2" 2>/dev/null
}

out="$(run_x86 lam x86)"; [ "$out" = "12" ] && ok "x86-64: Lambda mit Struct-Rueckgabe liefert 12" || bad "x86-64: Lambda liefert '$out' statt 12"
out="$(run_x86 lamc x86c)"; [ "$out" = "15" ] && ok "x86-64: erfasstes Lambda mit Struct-Rueckgabe liefert 15" || bad "x86-64: erfasstes Lambda liefert '$out' statt 15"
out="$(run_x86 ganz x86g)"; [ "$out" = "5" ] && ok "x86-64 Gegenprobe: Lambda mit int64-Rueckgabe liefert 5" || bad "x86-64 Gegenprobe liefert '$out' statt 5"

if [ -n "$QEMU_ARM64" ]; then
  "$LYXC" --target=arm64 --std-path="$ROOT" "$TMP/lam.lyx" -o "$TMP/arm" >"$TMP/arm.log" 2>&1
  out="$(cd "$TMP" && "$QEMU_ARM64" ./arm 2>/dev/null)"
  [ "$out" = "12" ] && ok "arm64 (qemu): Lambda mit Struct-Rueckgabe liefert 12" || bad "arm64 (qemu): Ausgabe '$out' statt 12"
else
  bad "arm64: qemu-aarch64 fehlt -- der Lauf ist kein Nachweis"
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
