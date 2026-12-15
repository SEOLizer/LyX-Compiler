#!/usr/bin/env bash
# tests/generics_cross_unit_3160_test.sh — #3160: ein generischer Typ einer
# ANDEREN Unit nimmt einen Typ der RUFENDEN Unit als Typargument.
#
# Bis 1.3.4L wurde `Box<Punkt>` mit Box aus Unit A und Punkt aus der Wurzel
# (oder aus einer dritten Unit) an der Stelle des Parsers abgewiesen (#2143):
# die Instanz entstand in A, und dort ist Punkt unbekannt. Jetzt entsteht sie
# in der Wurzel-Unit (Parser.GtVorlageEinhaengen), sobald A importiert ist.
#
# Gemessen wird die AUSGABE auf x86_64, arm64 und riscv (qemu): gleich auf
# allen dreien UND gleich dem festen Sollwert. Die Gegenseiten werden laut
# abgewiesen -- mit der Meldung, die den Grund nennt.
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

# uebersetze <ziel> <datei> <ausgabe> [verzeichnis]
uebersetze() {
  ( cd "${4:-$TMP}" && timeout 240 "$LYXC" --std-path="$ROOT" -I . --target="$1" "$2" -o "$3" ) >"$3.log" 2>&1
}

pruefe() {  # name, datei, soll, verzeichnis — Wert auf allen Zielen, gleich dem Sollwert
  local t x86aus="" aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! uebersetze "$t" "$2" "$TMP/p" "$4"; then
      nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -iE 'error|lyxc:' "$TMP/p.log"))"; continue
    fi
    aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=${PIPESTATUS[0]}
    [ "$t" = linux ] && x86aus="$aus"
    if [ "$aus" = "$3" ] && [ "$rc" = 0 ] && [ "$aus" = "$x86aus" ]; then ok "$1 [$t]: [$aus]"
    else nok "$1 [$t]: [$aus] rc=$rc statt [$3] (x86: [$x86aus])"; fi
  done
}

abgewiesen() {  # name, datei, muster, verzeichnis — laut, ohne Erzeugnis, Meldung nennt den Grund
  local t
  for t in linux arm64 riscv; do
    rm -f "$TMP/r"
    if uebersetze "$t" "$2" "$TMP/r" "$4"; then nok "$1 [$t]: uebersetzt, statt abzuweisen"; continue; fi
    if [ -e "$TMP/r" ]; then nok "$1 [$t]: Erzeugnis trotz Fehler"; continue; fi
    if grep -q -- "$3" "$TMP/r.log"; then ok "$1 [$t]: laut abgewiesen"
    else nok "$1 [$t]: Meldung ohne '$3': $(head -c 200 "$TMP/r.log")"; fi
  done
}

BOX_GA='unit ga;
pub type Box<T> = class {
  v: T;
  fn Get(): T { return self.v; }
  fn Setze(x: T) { self.v := x; }
};
'

# ── (1) Der Fall aus dem Issue: Box aus ga, Punkt aus main ──────────────────
mkdir -p "$TMP/u1"
printf '%s' "$BOX_GA" > "$TMP/u1/ga.lyx"
cat > "$TMP/u1/main.lyx" <<'EOF'
import ga;
type Punkt = struct { x: int64; y: int64; };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  var p: Punkt;
  p.x := 3;
  p.y := 4;
  b.Setze(p);
  var q: Punkt := b.Get();
  PrintLn(StrFromInt(q.x + q.y));
  return 0;
}
EOF
pruefe "(1) Box<Punkt>: Punkt der Wurzel-Unit, Feldsumme" main.lyx "7|" "$TMP/u1"

# ── (2) Punkt aus einer DRITTEN Unit, mehrere Nennungen, geschachtelt ───────
mkdir -p "$TMP/u2"
printf '%s' "$BOX_GA" > "$TMP/u2/ga.lyx"
cat > "$TMP/u2/gb.lyx" <<'EOF'
unit gb;
pub type Punkt = struct { x: int64; y: int64; };
pub fn mk(x: int64, y: int64): Punkt { var p: Punkt; p.x := x; p.y := y; return p; }
EOF
cat > "$TMP/u2/main.lyx" <<'EOF'
import ga;
import gb;
fn main(): int64 {
  var p: Punkt := mk(10, 20);
  var b1: Box<Punkt> := new Box<Punkt>();
  var b2: Box<Punkt> := new Box<Punkt>();
  b1.Setze(p);
  b2 := b1;
  var q: Punkt := b2.Get();
  PrintLn(StrFromInt(q.x + q.y));
  var bb: Box<Box<Punkt>> := new Box<Box<Punkt>>();
  bb.Setze(b1);
  var r: Punkt := bb.Get().Get();
  PrintLn(StrFromInt(r.y));
  return 0;
}
EOF
pruefe "(2) Punkt aus dritter Unit, zwei Nennungen (ein Typ), geschachtelt" main.lyx "30|20|" "$TMP/u2"

# ── (3) Struct mit Gleitkommafeld: Layout der Instanz ───────────────────────
mkdir -p "$TMP/u3"
printf '%s' "$BOX_GA" > "$TMP/u3/ga.lyx"
cat > "$TMP/u3/main.lyx" <<'EOF'
import ga;
type Messung = struct { a: int64; b: f64; c: int64; };
fn main(): int64 {
  var b: Box<Messung> := new Box<Messung>();
  var m: Messung;
  m.a := 1;
  m.b := 2.5;
  m.c := 4;
  b.Setze(m);
  var q: Messung := b.Get();
  PrintLn(StrFromInt(q.c + (q.b * 2.0) as int64 + q.a * 100));
  return 0;
}
EOF
pruefe "(3) Struct mit f64-Feld als Typargument" main.lyx "109|" "$TMP/u3"

# ── (4) Gegenseite: Typargument, das keine der beiden Units kennt ───────────
mkdir -p "$TMP/u4"
printf '%s' "$BOX_GA" > "$TMP/u4/ga.lyx"
cat > "$TMP/u4/main.lyx" <<'EOF'
import ga;
fn main(): int64 {
  var b: Box<Gibtsnicht> := new Box<Gibtsnicht>();
  return 0;
}
EOF
abgewiesen "(4) Gegenseite: Typargument, das keine der beiden Units kennt" main.lyx "unbekannter Typ als Typargument" "$TMP/u4"

# ── (5) Gegenseite: privater Helfer der Deklarations-Unit im Rumpf ──────────
# Der Rumpf der Vorlage ruft `geheim` (nicht pub). In der Wurzel-Unit ist das
# nicht sichtbar; die Meldung nennt das, statt still die Instanz zu bauen.
mkdir -p "$TMP/u5"
cat > "$TMP/u5/gh.lyx" <<'EOF'
unit gh;
fn geheim(x: int64): int64 { return x * 3; }
pub type Box<T> = class {
  v: T;
  fn Get(): T { return self.v; }
  fn Drei(): int64 { return geheim(7); }
};
EOF
cat > "$TMP/u5/main.lyx" <<'EOF'
import gh;
type P = class { x: int64; };
fn main(): int64 {
  var b: Box<P> := new Box<P>();
  return 0;
}
EOF
abgewiesen "(5) Gegenseite: privater Helfer im Rumpf der Vorlage" main.lyx "ist in Unit 'gh' nicht pub" "$TMP/u5"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
