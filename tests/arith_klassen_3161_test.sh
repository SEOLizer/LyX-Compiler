#!/usr/bin/env bash
# tests/arith_klassen_3161_test.sh — #3161: Rechenoperator auf Klassen- und
# Interface-Operanden.
#
# `a + b` auf zwei Interface-Referenzen ohne Ueberladung lief still als
# Zeigersumme (264181231362048 statt einer Fehlermeldung). Die Regel weist
# das laut ab, laesst aber die Ueberladung (a.Add(b) auf dem linken Operanden,
# auch geerbt) und den Vergleich `==` unberuehrt.
#
# Beide Seiten gemessen: abgewiesen wird der Fall ohne Methode, angenommen der
# Fall mit Methode. Gemessen auf x86_64, arm64 und riscv (qemu).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/*.bin "$TMP"/p; rmdir "$TMP" 2>/dev/null' EXIT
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

# uebersetze <ziel> <datei> <ausgabe>
uebersetze() {
  ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" -I . --target="$1" "$2" -o "$3" ) >"$3.log" 2>&1
}

# laut <name> <datei> <meldung> — Uebersetzung schlaegt fehl und nennt die Meldung
laut() {
  local t
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if uebersetze "$t" "$2" "$TMP/p"; then nok "$1 [$t]: uebersetzt, statt abzuweisen"; continue; fi
    if grep -q "$3" "$TMP/p.log"; then ok "$1 [$t]: laut abgewiesen"
    else nok "$1 [$t]: abgewiesen, aber ohne Meldung '$3': $(grep -m1 -i 'error\|lyxc:' "$TMP/p.log")"; fi
  done
}

# laeuft <name> <datei> <soll> — uebersetzt, laeuft mit rc 0, Ausgabe gleich dem Sollwert
laeuft() {
  local t aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! uebersetze "$t" "$2" "$TMP/p"; then nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -i 'error\|lyxc:' "$TMP/p.log"))"; continue; fi
    aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=${PIPESTATUS[0]}
    if [ "$aus" = "$3" ] && [ "$rc" = 0 ]; then ok "$1 [$t]: [$aus]"
    else nok "$1 [$t]: [$aus] rc=$rc statt [$3]"; fi
  done
}

# ── (1) Interface ohne Ueberladung: laut abgewiesen ────────────────────────
cat > "$TMP/iface_ohne_add.lyx" <<'EOF'
type Zahl = interface { fn Wert(): int64; };
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
fn addiere(a: Zahl, b: Zahl): int64 { return a + b; }
fn main(): int64 {
  var p: Punkt := new Punkt();
  PrintLn(StrFromInt(addiere(p, p)));
  return 0;
}
EOF
laut "(1) Interface-Operanden ohne Add" iface_ohne_add.lyx "#3161"

# ── (2) Klasse ohne Add: dieselbe Rechnung laut abgewiesen ──────────────────
cat > "$TMP/ohne_add.lyx" <<'EOF'
type Basis = class {
  x: int64;
  fn Init(px: int64) { self.x := px; }
};
fn main(): int64 {
  var a: Basis := new Basis(); a.Init(5);
  var b: Basis := new Basis(); b.Init(6);
  var c: int64 := a + b;
  PrintLn(StrFromInt(c));
  return 0;
}
EOF
laut "(2) Klasse ohne Add" ohne_add.lyx "#3161"

# ── (3) Skalar links, Klasse rechts: keine Dispatch-Stelle, laut ────────────
cat > "$TMP/skalar_links.lyx" <<'EOF'
type Punkt = class { x: int64; fn Wert(): int64 { return self.x; } };
fn main(): int64 {
  var p: Punkt := new Punkt();
  PrintLn(StrFromInt(2 + p));
  return 0;
}
EOF
laut "(3) Skalar links, Klassenoperand rechts" skalar_links.lyx "#3161"

# ── (4) Ueberladung auf der Klasse: angenommen, Wert stimmt ─────────────────
cat > "$TMP/add_eigen.lyx" <<'EOF'
type Vec = class {
  x: int64;
  fn Init(px: int64) { self.x := px; }
  fn Add(o: Vec): int64 { return self.x + o.x; }
};
fn main(): int64 {
  var a: Vec := new Vec(); a.Init(3);
  var b: Vec := new Vec(); b.Init(4);
  var c: int64 := a + b;
  PrintLn(StrFromInt(c));
  return 0;
}
EOF
laeuft "(4) Ueberladung Add auf der Klasse" add_eigen.lyx "7|"

# ── (5) Ueberladung, geerbt ueber extends: angenommen, Wert stimmt ──────────
cat > "$TMP/add_geerbt.lyx" <<'EOF'
type Basis = class {
  x: int64;
  fn Init(px: int64) { self.x := px; }
  fn Add(o: Basis): int64 { return self.x + o.x; }
};
type Kind = class extends Basis { fn Nichts(): int64 { return 0; } };
fn main(): int64 {
  var a: Kind := new Kind(); a.Init(5);
  var b: Kind := new Kind(); b.Init(6);
  var c: int64 := a + b;
  PrintLn(StrFromInt(c));
  return 0;
}
EOF
laeuft "(5) Ueberladung Add, geerbt ueber extends" add_geerbt.lyx "11|"

# ── (6) Vergleich zweier Interface-Referenzen bleibt erlaubt ────────────────
cat > "$TMP/gleich.lyx" <<'EOF'
type Zahl = interface { fn Wert(): int64; };
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
fn gleich(a: Zahl, b: Zahl): int64 { if (a == b) { return 1; } return 0; }
fn main(): int64 {
  var p: Punkt := new Punkt();
  PrintLn(StrFromInt(gleich(p, p)));
  return 0;
}
EOF
laeuft "(6) Vergleich == auf Interface-Referenzen" gleich.lyx "1|"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
