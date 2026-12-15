#!/usr/bin/env bash
# tests/generics_std_3162_test.sh — #3162: generische Typen in der stdlib.
#
# std.paar (Paar<A,B>) wird importiert und mit Werten benutzt, nicht nur
# uebersetzt. Gemessen auf x86_64, arm64 und riscv (qemu): gleich auf allen
# dreien UND gleich dem festen Sollwert.
#
# Nicht hier (in #3162 blockiert, siehe Bericht): Liste<T> (Anhaengen braucht
# `push` auf dynamischen Arrays, das die IR-Ziele nicht kennen), Option<T> und
# Result<T,E> (Summentyp, braucht #3164).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

lauf() {  # ziel, binary
  case "$1" in
    linux) ( cd "$TMP" && timeout 30 "$2" ) ;;
    arm64) ( cd "$TMP" && timeout 30 "$QEMU_ARM64" "$2" ) ;;
    riscv) ( cd "$TMP" && timeout 30 "$QEMU_RISCV64" "$2" ) ;;
  esac
}

# uebersetze <ziel> <datei> <ausgabe> — Verzeichnis TMP, Bibliothek ueber --std-path
uebersetze() {
  ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" -I . --target="$1" "$2" -o "$3" ) >"$3.log" 2>&1
}

pruefe() {  # name, datei, soll — Ausgabe auf allen Zielen, gleich dem Sollwert
  local t x86aus="" aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! uebersetze "$t" "$2" "$TMP/p"; then
      nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -iE 'error|lyxc:' "$TMP/p.log"))"; continue
    fi
    aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=${PIPESTATUS[0]}
    [ "$t" = linux ] && x86aus="$aus"
    if [ "$aus" = "$3" ] && [ "$rc" = 0 ] && [ "$aus" = "$x86aus" ]; then ok "$1 [$t]: [$aus]"
    else nok "$1 [$t]: [$aus] rc=$rc statt [$3] (x86: [$x86aus])"; fi
  done
}

# ── (1) Paar<A,B> mit Zahlen, Gleitkomma und eigenem Struct ─────────────────
cat > "$TMP/paar.lyx" <<'EOF'
import std.paar;
type Punkt = struct { x: int64; y: f64; };
fn main(): int64 {
  var pa: Paar<int64, f64> := new Paar<int64, f64>();
  pa.a := 4;
  pa.b := 1.5;
  var pa2: int64 := (pa.b * 2.0) as int64;
  PrintLn(StrFromInt(pa.a));
  PrintLn(StrFromInt(pa2));
  var pp: Paar<Punkt, int64> := new Paar<Punkt, int64>();
  var p: Punkt;
  p.x := 3;
  p.y := 2.5;
  pp.a := p;
  pp.b := 9;
  var y2: int64 := (pp.a.y * 2.0) as int64;
  PrintLn(StrFromInt(pp.a.x));
  PrintLn(StrFromInt(pp.b));
  PrintLn(StrFromInt(y2));
  return 0;
}
EOF
pruefe "(1) Paar<int64,f64> und Paar<Punkt,int64>" paar.lyx "4|3|3|9|5|"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
