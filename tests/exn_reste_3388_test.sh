#!/usr/bin/env bash
# tests/exn_reste_3388_test.sh — #3388: Reste aus #3282/#3277/#3275/#3276.
#
# (1) finally auf dem Wurfweg: `try { f(); } finally { ... }` OHNE catch lief im
#     typisierten Programm (ein catch mit Typ irgendwo) auf x86 NICHT -- der
#     Wurfweg ging an cg_catchTyp vorbei, das das finally erzeugt (#3282).
# (2) Nutzlast bleibt beim Abwickeln stehen: ein defer, das in seinem Rahmen
#     selbst wirft und faengt, ueberschrieb den Ausnahmewert des unterwegs
#     befindlichen Wurfs (Landepunkt des Rahmen-Halts, #1334); ebenso ein finally,
#     das dieselbe Wurfstelle erneut durchlaeuft (feste Puffer je Stelle). Gemessen
#     an den Werten, x86/arm64/riscv64.
# (3) Typkennung: ein anders benannter, gleichkennungiger Typ aus einer ANDEREN
#     Unit macht den Wurf laut (der Code der Unit ist nicht in diesem Lauf).
# (4) Operanden der Klassenregel (#3161): Ergebnis eines Aufrufs mit Argumenten und
#     eines Methodenaufrufs rechnete still als Zeigersumme.
# (5) Rumpfregel (#3277): `o.v + o.v` mit o vom Typ der Vorlage.
# (6) Parse-Cache (#3276): mehr als 256 Units, danach Vorlageninstanzen in einer
#     Nicht-Wurzel-Unit -- der Cache gab bei 256 Eintraegen still auf.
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
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

bau() { # dir datei ziel ausgabe
  ( cd "$1" && timeout 300 "$LYXC" --std-path="$ROOT" -I . --target="$3" "$2" -o "$4" ) >"$4.log" 2>&1
}
lauf() { # ziel binary
  case "$1" in
    x86_64) timeout 30 "$2" ;;
    arm64) timeout 60 "$QEMU_ARM64" "$2" ;;
    riscv64) timeout 60 "$QEMU_RISCV64" "$2" ;;
  esac
}
# werte <name> <dir> <datei> <soll>   auf drei Zielen
werte() {
  local t aus
  for t in x86_64 arm64 riscv64; do
    rm -f "$2/p.$t"
    if ! bau "$2" "$3" "$t" "$2/p.$t"; then nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -i 'error\|Parse' "$2/p.$t.log"))"; continue; fi
    aus="$(lauf $t "$2/p.$t" 2>/dev/null | tr '\n' '|')"
    if [ "$aus" = "$4" ]; then ok "$1 [$t]: [$aus]"; else nok "$1 [$t]: [$aus] statt [$4]"; fi
  done
}
laut() { # name dir datei meldung
  rm -f "$2/p.x86_64"
  if bau "$2" "$3" x86_64 "$2/p.x86_64"; then nok "$1: uebersetzt, haette abgewiesen werden muessen"
  elif grep -q "$4" "$2/p.x86_64.log"; then ok "$1"
  else nok "$1: abgewiesen, aber ohne '$4': $(grep -m1 -i 'error' "$2/p.x86_64.log")"; fi
}
mkdir -p "$TMP/a"

# ── (1) finally ohne catch im typisierten Programm ───────────────────────────
cat > "$TMP/a/fin.lyx" <<'LYXEOF'
import src.std.io;
type E = struct { a: int64; b: int64; };
fn wirf(x: int64) {
  var e: E; e.a := x; e.b := x * 10;
  var i: int64 := 0;
  while (i < 3) { i := i + 1; }
  if (i == 3) { throw e; }
}
fn main(): int64 {
  var r2: int64 := 0;
  try {
    try { wirf(2); } finally { PrintLn(7); }
  } catch (e2: E) { r2 := e2.a * 1000 + e2.b; }
  PrintLn(r2);
  return 0;
}
LYXEOF
werte "(1) finally ohne catch laeuft auf dem Wurfweg" "$TMP/a" fin.lyx "7|2020|"

# ── (2) Nutzlast ueberlebt defer und finally, die selbst werfen und fangen ───
cat > "$TMP/a/pay.lyx" <<'LYXEOF'
import src.std.io;
type E = struct { a: int64; b: int64; };
fn wirf(x: int64) {
  var e: E; e.a := x; e.b := x * 10;
  var i: int64 := 0;
  while (i < 3) { i := i + 1; }
  if (i == 3) { throw e; }
}
fn innen() { try { wirf(99); } catch (q: E) { PrintLn(q.a); } }
fn mitDefer() { defer innen(); wirf(1); }
fn main(): int64 {
  var r: int64 := 0;
  try { mitDefer(); } catch (e: E) { r := e.a * 1000 + e.b; }
  PrintLn(r);
  var r2: int64 := 0;
  try {
    try { wirf(2); } finally { innen(); }
  } catch (e2: E) { r2 := e2.a * 1000 + e2.b; }
  PrintLn(r2);
  return 0;
}
LYXEOF
werte "(2) Nutzlast (Struct) nach defer/finally mit eigenem Wurf" "$TMP/a" pay.lyx "99|1010|99|2020|"
cat > "$TMP/a/payint.lyx" <<'LYXEOF'
import src.std.io;
fn w(x: int64) { var i: int64 := 0; while (i < 3) { i := i + 1; } if (i == 3) { throw x; } }
fn innen() { try { w(99); } catch (q: int64) { } }
fn mitDefer() { defer innen(); w(1); }
fn main(): int64 {
  var r: int64 := 0;
  try { mitDefer(); } catch (e: int64) { r := e; }
  PrintLn(r);
  return 0;
}
LYXEOF
werte "(2b) Nutzlast (int64) nach defer mit eigenem Wurf" "$TMP/a" payint.lyx "1|"
# Wiederverwendung der Bloecke: Wuerfe verschiedener Groesse, Weiterwurf aus dem catch
cat > "$TMP/a/pool.lyx" <<'LYXEOF'
import src.std.io;
type Klein = struct { a: int64; b: int64; };
type Gross = struct { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; };
fn wirfK(i: int64) { var k: Klein; k.a := i; k.b := i * 2; throw k; }
fn wirfG(i: int64) { var g: Gross; g.a := i; g.b := 1; g.c := 2; g.d := 3; g.e := 4; g.f := i * 3; throw g; }
fn mitte(i: int64) {
  try { wirfK(i); } catch (k: Klein) { var g: Gross; g.a := k.a; g.b := k.b; g.c := 0; g.d := 0; g.e := 0; g.f := 7; throw g; }
}
fn main(): int64 {
  var summe: int64 := 0;
  var i: int64 := 1;
  while (i <= 2000) {
    try { mitte(i); } catch (g: Gross) { summe := summe + g.a + g.b + g.f; }
    try { wirfG(i); } catch (g2: Gross) { summe := summe + g2.a + g2.b + g2.c + g2.d + g2.e + g2.f; }
    i := i + 1;
  }
  PrintLn(summe);
  return 0;
}
LYXEOF
# je i: (i + 2i + 7) + (i + 1+2+3+4 + 3i) = 7i + 17;  Summe i=1..2000: 7*2001000 + 34000
werte "(2c) Blockwiederverwendung, Weiterwurf, zwei Groessen" "$TMP/a" pool.lyx "14041000|"

# ── (3) Typkennung gegen einen sichtbaren Typ einer anderen Unit ─────────────
mkdir -p "$TMP/k"
cat > "$TMP/k/tk.lyx" <<'LYXEOF'
unit tk;
pub type FicYGLi = struct { y: int64; };
pub fn Wert(): int64 { return 5; }
LYXEOF
for paar in "FMvKXsh laut" "FMvKXsj ok"; do
  set -- $paar
  cat > "$TMP/k/m.lyx" <<LYXEOF
import src.std.io;
import tk;
type $1 = struct { x: int64; };
fn main(): int64 {
  var a: $1; a.x := 1;
  var r: int64 := 0;
  try { throw a; } catch (e: $1) { r := e.x; }
  PrintLn(r + Wert());
  return 0;
}
LYXEOF
  if [ "$2" = laut ]; then laut "(3) $1 gegen FicYGLi aus Unit tk" "$TMP/k" m.lyx "#3282"
  else
    if bau "$TMP/k" m.lyx x86_64 "$TMP/k/p" && [ "$("$TMP/k/p")" = "6" ]; then ok "(3) $1 (andere Kennung) laeuft: 6"
    else nok "(3) $1 sollte laufen: $(grep -m1 -i error "$TMP/k/p.log")"; fi
  fi
done

# ── (4) Klassenregel: Aufruf mit Argument und Methodenaufruf als Operand ─────
mkdir -p "$TMP/o"
KL='type Punkt = class { x: int64; fn Selbst(): Punkt { return self; } };
type Pa = class { x: int64; fn Add(o: Punkt): int64 { return 41; } fn Selbst(): Pa { return self; } };
fn Hol(p: int64): Punkt { return new Punkt(); }'
i=0
for rumpf in 'var q: Punkt := Hol(1) + Hol(2);' 'var q: int64 := 1 + Hol(2);' 'var p: Punkt := new Punkt(); var q: Punkt := p.Selbst() + p;' 'var p: Punkt := new Punkt(); var q: Punkt := p.Selbst().Selbst() + p;' 'var p: Punkt := new Punkt(); var q: int64 := 1 + p.Selbst();'; do
  i=$((i+1))
  printf '%s\nfn main(): int64 { %s return 0; }\n' "$KL" "$rumpf" > "$TMP/o/k$i.lyx"
  laut "(4) Operand abgewiesen: $rumpf" "$TMP/o" "k$i.lyx" "#3161: Rechenoperator auf einem Klassen"
done
# Gegenseite: eine Klasse MIT Add (Ueberladung) rechnet ueber ihre Methode; Zahlen rechnen
printf '%s\nfn main(): int64 { var p: Pa := new Pa(); var u: Punkt := new Punkt(); var q: int64 := p.Selbst() + u; var z: int64 := Hol(1).x + 1; PrintLn(q + z); return 0; }\n' "$KL" > "$TMP/o/ok.lyx"
sed -i '1i import src.std.io;' "$TMP/o/ok.lyx"
if bau "$TMP/o" ok.lyx x86_64 "$TMP/o/p" && [ "$("$TMP/o/p")" = "42" ]; then ok "(4) Gegenseite: Methodenaufruf mit Add rechnet ueber die Methode (42)"
else nok "(4) Gegenseite: sollte laufen und 42 liefern: $(grep -m1 -i error "$TMP/o/p.log")"; fi

# ── (5) Rumpfregel: anderer Empfaenger vom Typ der Vorlage ───────────────────
mkdir -p "$TMP/g"
ZAHL='type Zahl = interface { fn Wert(): int64; };
type Punkt = class implements Zahl { x: int64; fn Wert(): int64 { return self.x; } fn Add(o: Punkt): Punkt { return o; } };'
for rumpf in 'fn S(o: Box<T>): T { return o.v + o.v; }' 'fn S(o: Box<T>): T { return o.Hol() + o.Hol(); }'; do
  printf '%s\ntype Box<T: Zahl> = class { v: T; fn Hol(): T { return self.v; } %s };\nfn main(): int64 { var b: Box<Punkt> := new Box<Punkt>(); return 0; }\n' "$ZAHL" "$rumpf" > "$TMP/g/r.lyx"
  laut "(5) Rumpfregel: $rumpf" "$TMP/g" r.lyx "Rechenoperator auf einem Typparameter"
done
printf '%s\ntype Box<T: Zahl> = class { v: T; n: int64; fn S(o: Box<T>): int64 { return o.n + o.n; } };\nfn main(): int64 { var b: Box<Punkt> := new Box<Punkt>(); b.n := 4; PrintLn(StrFromInt(b.S(b))); return 0; }\n' "$ZAHL" > "$TMP/g/ok.lyx"
sed -i '1i import src.std.io;' "$TMP/g/ok.lyx"
if bau "$TMP/g" ok.lyx x86_64 "$TMP/g/p" && [ "$("$TMP/g/p")" = "8" ]; then ok "(5) Gegenseite: o.n + o.n (int64-Feld) rechnet (8)"
else nok "(5) Gegenseite: $(grep -m1 -i error "$TMP/g/p.log")"; fi

# ── (6) Parse-Cache: 300 Units, dann eine Nicht-Wurzel-Unit mit Vorlageninstanz ─
mkdir -p "$TMP/c"
i=1; while [ $i -le 300 ]; do printf 'unit f%03d;\npub fn F%03d(): int64 { return %d; }\n' $i $i $i > "$TMP/c/f$(printf %03d $i).lyx"; i=$((i+1)); done
cat > "$TMP/c/ua.lyx" <<'LYXEOF'
unit ua;
pub type Box<T> = class { v: T; fn Hole(): int64 { return 1; } fn Setze(x: T) { self.v := x; } fn Get(): T { return self.v; } };
LYXEOF
cat > "$TMP/c/uc.lyx" <<'LYXEOF'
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
LYXEOF
{ echo 'import src.std.io;'; i=1; while [ $i -le 300 ]; do printf 'import f%03d;\n' $i; i=$((i+1)); done
  echo 'import uc;'; echo 'fn main(): int64 { PrintLn(StrFromInt(Mache() + F300() - 300)); return 0; }'; } > "$TMP/c/main.lyx"
werte "(6) 300 Units, dann Vorlageninstanz in Nicht-Wurzel-Unit" "$TMP/c" main.lyx "42|"

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
