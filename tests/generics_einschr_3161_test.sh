#!/usr/bin/env bash
# tests/generics_einschr_3161_test.sh — #3161: Einschraenkung `T: I` an generischen
# Typen, geprueft bei der Instanzierung, und die Rumpfregel dazu.
#
# Beidseitig: ein Typargument, das die Methoden von I hat, wird angenommen; eines,
# dem eine Methode fehlt, wird mit dem Namen der Methode abgewiesen. Eingebaute
# Typen haben keine Methoden. In der Vorlage darf ein Rechenoperator nicht auf
# einem eingeschraenkten Typparameter stehen; ohne Einschraenkung bleibt er
# erlaubt. Gemessen auf x86_64, arm64 und riscv (qemu).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/*.bin "$TMP"/p "$TMP"/*.log; rmdir "$TMP" 2>/dev/null' EXIT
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
  local dir="${4:-$TMP}"
  ( cd "$dir" && timeout 240 "$LYXC" --std-path="$ROOT" -I . --target="$1" "$2" -o "$3" ) >"$3.log" 2>&1
}

# laut <name> <datei> <meldung> [verzeichnis] — Uebersetzung schlaegt fehl, Meldung nennt <meldung>
laut() {
  local t dir="${4:-$TMP}"
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if uebersetze "$t" "$2" "$TMP/p" "$dir"; then nok "$1 [$t]: uebersetzt, statt abzuweisen"; continue; fi
    if grep -q "$3" "$TMP/p.log"; then ok "$1 [$t]: laut abgewiesen"
    else nok "$1 [$t]: abgewiesen, aber ohne '$3': $(grep -m1 -i 'error\|lyxc:\|Parse' "$TMP/p.log")"; fi
  done
}

# laeuft <name> <datei> <soll> — uebersetzt, laeuft mit rc 0, Ausgabe gleich dem Sollwert
laeuft() {
  local t aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! uebersetze "$t" "$2" "$TMP/p"; then nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -i 'error\|lyxc:\|Parse' "$TMP/p.log"))"; continue; fi
    aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=${PIPESTATUS[0]}
    if [ "$aus" = "$3" ] && [ "$rc" = 0 ]; then ok "$1 [$t]: [$aus]"
    else nok "$1 [$t]: [$aus] rc=$rc statt [$3]"; fi
  done
}

ZAHL='type Zahl = interface { fn Wert(): int64; };'

# ── (1) Erfuellend: Klasse mit der Methode, Typargument angenommen ───────────
cat > "$TMP/erfuellt.lyx" <<EOF
$ZAHL
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laeuft "(1) erfuellend: Punkt hat Wert" erfuellt.lyx "1|"

# ── (2) Nicht erfuellend: implements ohne Methode (leerer Rumpf) laut ────────
cat > "$TMP/fehlt.lyx" <<EOF
$ZAHL
type Leer = class implements Zahl { x: int64; };
type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
fn main(): int64 {
  var b: Box<Leer> := new Box<Leer>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laut "(2) nicht erfuellend: implements ohne Methode" fehlt.lyx "Methode fehlt"
laut "(2b) Methodenname in der Meldung" fehlt.lyx "Wert"

# ── (3) Eingebauter Typ als Argument: keine Methoden, laut ───────────────────
cat > "$TMP/eingebaut.lyx" <<EOF
$ZAHL
type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
fn main(): int64 {
  var b: Box<int64> := new Box<int64>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laut "(3) eingebauter Typ als Argument" eingebaut.lyx "eingebaut"

# ── (4) Methode geerbt ueber extends: erfuellt ───────────────────────────────
cat > "$TMP/erbt.lyx" <<EOF
$ZAHL
type Basis = class { x: int64; fn Wert(): int64 { return self.x; } };
type Kind = class extends Basis { fn Nichts(): int64 { return 0; } };
type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
fn main(): int64 {
  var b: Box<Kind> := new Box<Kind>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laeuft "(4) Methode geerbt ueber extends" erbt.lyx "1|"

# ── (5) Methode vorhanden ohne implements: strukturell erfuellt (wie #3180) ──
cat > "$TMP/ohne_impl.lyx" <<EOF
$ZAHL
type Punkt = class { x: int64; fn Wert(): int64 { return self.x; } };
type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laeuft "(5) Methode ohne implements: strukturell erfuellt" ohne_impl.lyx "1|"

# ── (6) Rumpfregel: Rechnung auf eingeschraenktem T laut abgewiesen ──────────
cat > "$TMP/rechnung.lyx" <<EOF
$ZAHL
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
type Box<T: Zahl> = class {
  v: T;
  fn Summe(a: T, b: T): T { return a + b; }
};
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  var p: Punkt := new Punkt();
  var r: Punkt := b.Summe(p, p);
  return 0;
}
EOF
laut "(6) Rumpfregel: a + b auf T mit Einschraenkung" rechnung.lyx "Rechenoperator auf einem Typparameter"

# ── (6b) Gegenseite: ohne Einschraenkung bleibt die Rechnung erlaubt ─────────
cat > "$TMP/ohne_einschr.lyx" <<EOF
type Box<T> = class { v: T; fn Summe(a: T, b: T): T { return a + b; } };
fn main(): int64 {
  var b: Box<int64> := new Box<int64>();
  PrintLn(StrFromInt(b.Summe(1, 2)));
  return 0;
}
EOF
laeuft "(6b) Gegenseite: ohne Einschraenkung rechnet T" ohne_einschr.lyx "3|"

# ── (7) Vergleich == auf eingeschraenktem T bleibt erlaubt ───────────────────
cat > "$TMP/vergleich.lyx" <<EOF
$ZAHL
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
type Box<T: Zahl> = class {
  v: T;
  fn Gleich(a: T, b: T): int64 { if (a == b) { return 1; } return 0; }
};
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  var p: Punkt := new Punkt();
  PrintLn(StrFromInt(b.Gleich(p, p)));
  return 0;
}
EOF
laeuft "(7) Vergleich == auf eingeschraenktem T" vergleich.lyx "1|"

# ── (8) Vorlage in anderer Unit (#3275): die Einschraenkung gilt ueber die Unit-Grenze ─
# Interface und Vorlage in ga, Typargument in der Wurzel. Beidseitig: das
# erfuellende Argument wird angenommen, das nicht erfuellende laut abgewiesen.
mkdir -p "$TMP/u8"
cat > "$TMP/u8/ga.lyx" <<EOF
unit ga;
pub $ZAHL
pub type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
EOF
cat > "$TMP/u8/main.lyx" <<'EOF'
import ga;
type Punkt = class { x: int64; fn Wert(): int64 { return self.x; } };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
for t in linux arm64 riscv; do
    rm -f "$TMP/p"; uebersetze "$t" main.lyx "$TMP/p" "$TMP/u8" || { nok "(8) erfuellend ueber Unit-Grenze [$t]: uebersetzt nicht ($(grep -m1 -i 'error\|Parse' "$TMP/p.log"))"; continue; }
    aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"
    if [ "$aus" = "1|" ]; then ok "(8) erfuellend ueber Unit-Grenze [$t]: [$aus]"; else nok "(8) erfuellend ueber Unit-Grenze [$t]: [$aus] statt [1|]"; fi
  done
mkdir -p "$TMP/u8b"
cp "$TMP/u8/ga.lyx" "$TMP/u8b/ga.lyx"
cat > "$TMP/u8b/main.lyx" <<'EOF'
import ga;
type Leer = class { x: int64; fn Anders(): int64 { return 1; } };
fn main(): int64 {
  var b: Box<Leer> := new Box<Leer>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laut "(8b) nicht erfuellend ueber Unit-Grenze: Methode fehlt" main.lyx "Methode fehlt" "$TMP/u8b"
laut "(8b') Methodenname in der Meldung" main.lyx "Wert" "$TMP/u8b"
mkdir -p "$TMP/u8c"
cp "$TMP/u8/ga.lyx" "$TMP/u8c/ga.lyx"
cat > "$TMP/u8c/main.lyx" <<'EOF'
import ga;
fn main(): int64 {
  var b: Box<int64> := new Box<int64>();
  PrintLn(StrFromInt(b.Hole()));
  return 0;
}
EOF
laut "(8c) eingebauter Typ ueber Unit-Grenze" main.lyx "eingebaut" "$TMP/u8c"
# Interface aus einer DRITTEN Unit: in der Unit der Vorlage nicht deklariert -> laut
mkdir -p "$TMP/u8d"
cat > "$TMP/u8d/gi.lyx" <<EOF
unit gi;
pub $ZAHL
EOF
cat > "$TMP/u8d/ga.lyx" <<'EOF'
unit ga;
import gi;
pub type Box<T: Zahl> = class { v: T; fn Hole(): int64 { return 1; } };
EOF
cp "$TMP/u8/main.lyx" "$TMP/u8d/main.lyx"
# #3388: das Interface aus der dritten Unit wird geprueft -- erfuellend angenommen,
# nicht erfuellend mit dem Methodennamen abgewiesen, zwei gleichnamige Interfaces
# in zwei Units sind nicht entscheidbar und bleiben laut.
for t in linux arm64 riscv; do
  rm -f "$TMP/p"; uebersetze "$t" main.lyx "$TMP/p" "$TMP/u8d" || { nok "(8d) Interface aus dritter Unit, erfuellend [$t]: uebersetzt nicht ($(grep -m1 -i 'error\|Parse' "$TMP/p.log"))"; continue; }
  aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"
  if [ "$aus" = "1|" ]; then ok "(8d) Interface aus dritter Unit, erfuellend [$t]: [$aus]"; else nok "(8d) Interface aus dritter Unit, erfuellend [$t]: [$aus] statt [1|]"; fi
done
mkdir -p "$TMP/u8f"
cp "$TMP/u8d/gi.lyx" "$TMP/u8d/ga.lyx" "$TMP/u8f/"
cp "$TMP/u8b/main.lyx" "$TMP/u8f/main.lyx"
laut "(8f) Interface aus dritter Unit, Methode fehlt" main.lyx "Methode fehlt" "$TMP/u8f"
laut "(8f') Methodenname in der Meldung" main.lyx "Wert" "$TMP/u8f"
mkdir -p "$TMP/u8g"
cp "$TMP/u8d/gi.lyx" "$TMP/u8d/ga.lyx" "$TMP/u8g/"
cat > "$TMP/u8g/gj.lyx" <<EOF
unit gj;
pub type Zahl = interface { fn Anders(): int64; };
EOF
{ echo 'import gj;'; cat "$TMP/u8d/main.lyx"; } > "$TMP/u8g/main.lyx"
laut "(8g) zwei gleichnamige Interfaces in zwei Units: laut" main.lyx "mehrere importierte Units" "$TMP/u8g"
# Rumpfregel ueber die Unit-Grenze
mkdir -p "$TMP/u8e"
cat > "$TMP/u8e/ga.lyx" <<EOF
unit ga;
pub $ZAHL
pub type Box<T: Zahl> = class { v: T; fn Summe(a: T, b: T): T { return a + b; } };
EOF
cat > "$TMP/u8e/main.lyx" <<'EOF'
import ga;
type Punkt = class { x: int64; fn Wert(): int64 { return self.x; } };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  return 0;
}
EOF
laut "(8e) Rumpfregel ueber die Unit-Grenze" main.lyx "Rechenoperator auf einem Typparameter" "$TMP/u8e"

# ── (11) #3277: Rumpfregel erfasst Feld- und Methodenaufruf-Operanden ────────
for v in 'return self.v + self.v;' 'return self.Hol() + self.Hol();' 'return 1 + self.v;'; do
  cat > "$TMP/feld.lyx" <<EOF
$ZAHL
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
type Box<T: Zahl> = class { v: T; fn Hol(): T { return self.v; } fn S(): T { $v } };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  return 0;
}
EOF
  laut "(11) Operand Feld/Methode: $v" feld.lyx "Rechenoperator auf einem Typparameter"
done
# Gegenseiten: Feld ohne Einschraenkung rechnet; Feld mit anderem Typ (int64) in
# eingeschraenkter Vorlage rechnet ebenfalls
cat > "$TMP/feld_ok.lyx" <<'EOF'
type Box<T> = class { v: T; n: int64; fn S(): T { return self.v + self.v; } };
fn main(): int64 {
  var b: Box<int64> := new Box<int64>();
  b.v := 21;
  PrintLn(StrFromInt(b.S()));
  return 0;
}
EOF
laeuft "(11b) Gegenseite: Feld ohne Einschraenkung rechnet" feld_ok.lyx "42|"
cat > "$TMP/feld_ok2.lyx" <<EOF
$ZAHL
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } };
type Box<T: Zahl> = class { v: T; n: int64; fn S(): int64 { return self.n + self.n + self.v.Wert(); } };
fn main(): int64 {
  var b: Box<Punkt> := new Box<Punkt>();
  b.n := 20;
  b.v := new Punkt();
  b.v.x := 2;
  PrintLn(StrFromInt(b.S()));
  return 0;
}
EOF
laeuft "(11c) Gegenseite: int64-Feld und Wert() rechnen in eingeschraenkter Vorlage" feld_ok2.lyx "42|"

# ── (9) Generisches Interface: Instanz je Typargument, Methode vorhanden ─────
cat > "$TMP/giface.lyx" <<'EOF'
type Iter<T> = interface { fn Naechster(): T; };
type Zaehler = class { n: int64; fn Naechster(): int64 { self.n += 1; return self.n; } };
fn Lauf(it: Iter<int64>): int64 { return it.Naechster() + it.Naechster(); }
fn main(): int64 {
  var z: Zaehler := new Zaehler();
  PrintLn(StrFromInt(Lauf(z)));
  return 0;
}
EOF
laeuft "(9) generisches Interface: Klasse mit Methode" giface.lyx "3|"

# ── (10) Generisches Interface: fehlende Methode laut, mit Name ─────────────
cat > "$TMP/giface_neg.lyx" <<'EOF'
type Iter<T> = interface { fn Naechster(): T; };
type Leer = class { n: int64; fn Anders(): int64 { return 1; } };
fn Lauf(it: Iter<int64>): int64 { return it.Naechster(); }
fn main(): int64 {
  var z: Leer := new Leer();
  PrintLn(StrFromInt(Lauf(z)));
  return 0;
}
EOF
laut "(10) generisches Interface: Methode fehlt" giface_neg.lyx "Methode fehlt"

# ── (12) #3278: `implements Iter<int64>` mit Typargument in der Klassenliste ─
cat > "$TMP/impl_ta.lyx" <<'EOF'
type Iter<T> = interface { fn Naechster(): T; };
type Z = class implements Iter<int64> { n: int64; fn Naechster(): int64 { self.n += 1; return self.n; } };
fn Lauf(it: Iter<int64>): int64 { return it.Naechster() + it.Naechster(); }
fn main(): int64 {
  var z: Z := new Z();
  PrintLn(StrFromInt(Lauf(z)));
  return 0;
}
EOF
laeuft "(12) implements Iter<int64>: Aufruf ueber die Schnittstelle" impl_ta.lyx "3|"
# Gegenseite: die Klasse nennt das Interface, hat die Methode aber nicht -> laut
sed 's/fn Naechster(): int64 { self.n += 1; return self.n; }/fn Anders(): int64 { return 1; }/' "$TMP/impl_ta.lyx" > "$TMP/impl_ta_neg.lyx"
laut "(12b) implements Iter<int64> ohne die Methode" impl_ta_neg.lyx "Naechster"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
