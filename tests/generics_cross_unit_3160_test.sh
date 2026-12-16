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

# ── (6) Gegenseite: Name der Vorlage, den die Wurzel selbst deklariert ──────
# Die Vorlage ruft `hilfe` aus ihrer Unit (1); die Wurzel hat ein eigenes
# `hilfe` (2). Ohne Pruefung wuerde der Rumpf in der Wurzel an 2 binden --
# still falsch.
mkdir -p "$TMP/u6"
cat > "$TMP/u6/ga.lyx" <<'EOF'
unit ga;
pub fn hilfe(): int64 { return 1; }
pub type Box<T> = class {
  v: T;
  fn Wert(): int64 { return hilfe(); }
};
EOF
cat > "$TMP/u6/main.lyx" <<'EOF'
import ga;
type Punkt = struct { x: int64; y: int64; };
fn hilfe(): int64 { return 2; }
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  PrintLn(StrFromInt(b.Wert()));
  return 0;
}
EOF
abgewiesen "(6) Gegenseite: Name der Vorlage, in der Wurzel schon belegt" main.lyx "#3160: ein Name der Vorlage" "$TMP/u6"

# ── (7) Name aus einer Unit, die die Vorlage importiert, nicht die Wurzel ───
mkdir -p "$TMP/u7"
cat > "$TMP/u7/z.lyx" <<'EOF'
unit z;
pub fn tief(): int64 { return 40; }
EOF
cat > "$TMP/u7/aw.lyx" <<'EOF'
unit aw;
import z;
pub type Box2<T> = class {
  v: T;
  fn Wert(): int64 { return tief(); }
};
EOF
cat > "$TMP/u7/main.lyx" <<'EOF'
import aw;
type Punkt = struct { x: int64; y: int64; };
fn main(): int64 {
  var b: Box2<Punkt> := new Box2<Punkt>();
  PrintLn(StrFromInt(b.Wert()));
  return 0;
}
EOF
pruefe "(7) Name aus einer Unit, die die Vorlage importiert" main.lyx "40|" "$TMP/u7"

# ── (8) Wurzel-Global gleichen Namens wie ein lokaler der Vorlage (falsche
# Abweisung waere ein Fehler): Vorlage deklariert `i` lokal, Wurzel global.
mkdir -p "$TMP/u8"
cat > "$TMP/u8/gl.lyx" <<'EOF'
unit gl;
pub type Box<T> = class {
  v: T;
  fn Zaehl(): int64 { var i: int64 := 0; while (i < 3) { i += 1; } return i; }
};
EOF
cat > "$TMP/u8/main.lyx" <<'EOF'
import gl;
type Punkt = struct { x: int64; y: int64; };
var i: int64 := 40;
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  PrintLn(StrFromInt(b.Zaehl() + i));
  return 0;
}
EOF
pruefe "(8) Wurzel-Global gleichen Namens wie lokale Variable der Vorlage" main.lyx "43|" "$TMP/u8"

# ── (9) Zwei Vorlagen aus verschiedenen Nicht-Root-Units, Wurzel-Anforderer ──
mkdir -p "$TMP/u9"
cat > "$TMP/u9/ua.lyx" <<'EOF'
unit ua;
pub type Box<T> = class { v: T; fn Hole(): int64 { return 1; } };
EOF
cat > "$TMP/u9/ub.lyx" <<'EOF'
unit ub;
pub type Kasten<T> = class { v: T; fn Hole(): int64 { return 2; } };
EOF
cat > "$TMP/u9/main.lyx" <<'EOF'
import ua;
import ub;
type Punkt = class { x: int64; };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  var k: Kasten<Punkt> := new Kasten<Punkt>();
  PrintLn(StrFromInt(b.Hole() + k.Hole()));
  return 0;
}
EOF
pruefe "(9) zwei Vorlagen in verschiedenen Nicht-Root-Units" main.lyx "3|" "$TMP/u9"

# ── (10) Nicht-Root-Anforderer (#3276): Box<PunktC> in unit uc, PunktC aus uc ──
# Die Instanz entsteht in uc (Parser der anfordernden Unit), nicht nur in der
# Wurzel. Gemessen wird der Wert, der ueber die Instanz laeuft (41 + 1), und
# eine zweite anfordernde Unit mit eigenem Typ.
mkdir -p "$TMP/u10"
cat > "$TMP/u10/ua.lyx" <<'EOF'
unit ua;
pub type Box<T> = class { v: T; fn Hole(): int64 { return 1; } fn Setze(x: T) { self.v := x; } fn Get(): T { return self.v; } };
EOF
cat > "$TMP/u10/uc.lyx" <<'EOF'
unit uc;
import ua;
type PunktC = class { x: int64; };
pub fn Mache(): int64 {
  var b: Box<PunktC> := new Box<PunktC>();
  var p: PunktC := new PunktC();
  p.x := 41;
  b.Setze(p);
  return b.Hole() + b.Get().x;
}
EOF
cat > "$TMP/u10/ud.lyx" <<'EOF'
unit ud;
import ua;
type PunktD = class { y: int64; };
pub fn MacheD(): int64 {
  var b: Box<PunktD> := new Box<PunktD>();
  var p: PunktD := new PunktD();
  p.y := 100;
  b.Setze(p);
  return b.Get().y;
}
EOF
cat > "$TMP/u10/main.lyx" <<'EOF'
import uc;
import ud;
fn main(): int64 {
  PrintLn(StrFromInt(Mache()));
  PrintLn(StrFromInt(MacheD()));
  return 0;
}
EOF
pruefe "(10) Nicht-Root-Anforderer: Instanz in der anfordernden Unit" main.lyx "42|100|" "$TMP/u10"

# ── (11) Gegenseite: unbekanntes Typargument in der Nicht-Wurzel-Unit bleibt laut
mkdir -p "$TMP/u11"
cp "$TMP/u10/ua.lyx" "$TMP/u11/ua.lyx"
cat > "$TMP/u11/uc.lyx" <<'EOF'
unit uc;
import ua;
pub fn Mache(): int64 {
  var b: Box<Gibtsnicht> := new Box<Gibtsnicht>();
  return 1;
}
EOF
cat > "$TMP/u11/main.lyx" <<'EOF'
import uc;
fn main(): int64 { PrintLn(StrFromInt(Mache())); return 0; }
EOF
abgewiesen "(11) Nicht-Root: unbekanntes Typargument laut" main.lyx "unknown type\|unbekannter Typ" "$TMP/u11"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
