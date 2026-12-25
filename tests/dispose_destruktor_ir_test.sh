#!/usr/bin/env bash
# tests/dispose_destruktor_ir_test.sh — #2054: `dispose` ruft den Destruktor
# auch auf den IR-Zielen; #2056: und auch dann, wenn er in einem anderen
# Modul steht (das fehlte auf ALLEN Zielen); #2059: und fuer jeden Operanden,
# nicht nur fuer eine lokal deklarierte Variable.
#
# Der x86-Weg ruft `Destroy` seit #1235. `lowerDispose` in ir_lower erzeugte
# bis 1.2.11B nur IRO_FREE — auf arm64 und riscv lief der Destruktor nie,
# ohne Meldung. Uebersetzt wurde fehlerfrei, das Programm endete mit rc 0.
#
# Wer einen Destruktor schreibt, tut das wegen seiner WIRKUNG. Gemessen wird
# deshalb nicht, ob das Programm durchlaeuft (das tat es vorher auch), sondern
# was der Destruktor hinterlaesst: er schreibt in eine Modulvariable, und
# `main` gibt sie zurueck. tests/class_lifecycle_test.sh prueft dasselbe ueber
# die Ausgabe, aber nur auf x86.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"   # #2048: beide Paketnamen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# $1 Ziel, $2 Quelle (relativ zu $3), $3 Arbeitsverzeichnis → setzt RC
# RC = Rueckgabewert des Programms, "B" = uebersetzt nicht, "Q" = kein qemu
lauf() {
  local ziel="$1" src="$2" wd="$3" bin="$TMP/b_$1" pre=""
  RC=""
  if ! ( cd "$wd" && timeout 300 "$LYXC" --std-path="$ROOT" --target="$ziel" "$src" -o "$bin" ) >"$TMP/bl.log" 2>&1; then
    RC="B"; return
  fi
  case "$ziel" in
    arm64) [ -n "$QEMU_ARM64" ]   || { RC="Q"; return; }; pre="$QEMU_ARM64" ;;
    riscv) [ -n "$QEMU_RISCV64" ] || { RC="Q"; return; }; pre="$QEMU_RISCV64" ;;
  esac
  RC="$( ( timeout 60 $pre "$bin" >/dev/null 2>&1 ) 2>/dev/null; echo $? )"
}

# $1 Beschreibung, $2 Quelle, $3 erwarteter Rueckgabewert, $4 Verzeichnis (optional)
alle_ziele() {
  local was="$1" src="$2" erw="$3" wd="${4:-$ROOT}" ziel
  for ziel in x86_64 arm64 riscv; do
    lauf "$ziel" "$src" "$wd"
    case "$RC" in
      B) nok "$was [$ziel]: uebersetzt nicht ($(grep -m1 -E '^lyxc:|error' "$TMP/bl.log"))" ;;
      Q) nok "$was [$ziel]: qemu fehlt — NICHT gemessen" ;;
      "$erw") ok "$was [$ziel] (rc=$RC)" ;;
      *) nok "$was [$ziel]: rc=$RC statt $erw" ;;
    esac
  done
}

echo "--- #2054: der Destruktor LAEUFT ---"
#
# Der Kernfall. Vor dem Fix auf arm64 und riscv: rc 40 — die Variable blieb
# unberuehrt.
cat > "$TMP/laeuft.lyx" <<'EOF'
unit main;
var gSpur: int64 := 0;
type K = class { v: int64;
  pub fn Destroy() { gSpur := gSpur + 1; } };
fn main(): int64 {
  var k: K := new K();
  dispose k;
  return gSpur + 40;
}
EOF
alle_ziele "dispose ruft Destroy genau einmal" "$TMP/laeuft.lyx" 41

echo
echo "--- der Destruktor sieht SEIN Objekt ---"
#
# `self` muss das Objekt sein, das freigegeben wird. Ein Aufruf mit falschem
# oder fehlendem Empfaenger liefe ebenfalls "genau einmal" — er laese nur ein
# anderes Feld. Zwei Objekte mit verschiedenen Werten, freigegeben wird das
# zweite.
cat > "$TMP/selbst.lyx" <<'EOF'
unit main;
var gWert: int64 := 0;
type K = class { v: int64;
  pub fn Destroy() { gWert := self.v; } };
fn main(): int64 {
  var a: K := new K();
  var b: K := new K();
  a.v := 11; b.v := 23;
  dispose b;
  return gWert;
}
EOF
alle_ziele "Destroy liest das Feld des freigegebenen Objekts" "$TMP/selbst.lyx" 23

echo
echo "--- Reihenfolge: erst der Destruktor, dann das Folgende ---"
#
# Die Spur wird als Ziffernfolge aufgebaut. 12 heisst: Destruktor (1), dann
# die Anweisung nach `dispose` (2). 21 hiesse, er liefe verspaetet; 2, er
# liefe gar nicht.
cat > "$TMP/folge.lyx" <<'EOF'
unit main;
var gFolge: int64 := 0;
type K = class { v: int64;
  pub fn Destroy() { gFolge := gFolge * 10 + 1; } };
fn main(): int64 {
  var k: K := new K();
  dispose k;
  gFolge := gFolge * 10 + 2;
  return gFolge;
}
EOF
alle_ziele "Destroy laeuft VOR der naechsten Anweisung" "$TMP/folge.lyx" 12

echo
echo "--- #1624: ein GEERBTER Destruktor zaehlt ---"
#
# Die Ableitung bringt keinen eigenen mit. Ohne den Lauf ueber die
# Vererbungskette waere der Test auch von einer Fassung erfuellt, die nur in
# der eigenen Klasse nachsieht.
cat > "$TMP/erbe.lyx" <<'EOF'
unit main;
var gSpur: int64 := 0;
type Basis = class { v: int64;
  pub fn Destroy() { gSpur := 7; } };
type Abl = class extends Basis { w: int64; };
fn main(): int64 {
  var a: Abl := new Abl();
  dispose a;
  return gSpur;
}
EOF
alle_ziele "Destroy aus der Basisklasse wird gerufen" "$TMP/erbe.lyx" 7

echo
echo "--- der EIGENE Destruktor gewinnt gegen den geerbten ---"
#
# Die andere Seite der Kette: haben beide einen, laeuft der der Ableitung —
# und nur der. 5 = nur Ableitung; 3 = nur Basis; 8 = beide.
cat > "$TMP/eigen.lyx" <<'EOF'
unit main;
var gSpur: int64 := 0;
type Basis = class { v: int64;
  pub fn Destroy() { gSpur := gSpur + 3; } };
type Abl = class extends Basis { w: int64;
  pub fn Destroy() { gSpur := gSpur + 5; } };
fn main(): int64 {
  var a: Abl := new Abl();
  dispose a;
  return gSpur;
}
EOF
alle_ziele "bei zwei Destruktoren laeuft nur der der Ableitung" "$TMP/eigen.lyx" 5

echo
echo "--- GEGENPROBE: eine Klasse OHNE Destruktor ---"
#
# Muss uebersetzen und laufen, ohne dass irgendetwas gerufen wird. Die laute
# Meldung im Lowerer ("Destruktor nicht aufloesbar") darf nur greifen, wenn
# sema einen vermerkt hat.
cat > "$TMP/ohne.lyx" <<'EOF'
unit main;
type K = class { v: int64; };
fn main(): int64 {
  var k: K := new K();
  k.v := 9;
  dispose k;
  return 9;
}
EOF
alle_ziele "dispose ohne Destruktor laeuft durch" "$TMP/ohne.lyx" 9

echo
echo "--- #2056: der Destruktor steht in einem ANDEREN MODUL ---"
#
# Bis 1.2.11C lief er dann auf KEINEM Ziel, auch nicht auf x86. sema vermerkt,
# ob eine Klasse einen Destruktor hat, und beide Codewege richten sich allein
# danach; fuer einen importierten Typ liegt sema die Deklaration aber nicht
# vor (SymNodeIdx == -1), und "nicht entscheidbar" wurde wie "hat keinen"
# gelesen. Seitdem gibt es den dritten Vermerk (2), bei dem der Codeweg selbst
# aufloest.
#
# Vier Lagen, weil jede einen anderen Zweig trifft:
#   importierte Klasse mit Destruktor      -> Vermerk 2, gefunden
#   lokale Ableitung, Basis importiert     -> Vermerk 2 ueber die Kette
#   lokale Ableitung MIT eigenem           -> Vermerk 1, die Basis bleibt aus
#   importierte Klasse OHNE Destruktor     -> Vermerk 2, nichts zu rufen
mkdir -p "$TMP/m/bib"
cat > "$TMP/m/bib/ding.lyx" <<'EOF'
unit bib.ding;
pub var gDingSpur: int64 := 0;
pub type Ding = class { v: int64;
  pub fn Destroy() { gDingSpur := gDingSpur + 31; } };
pub type Leer = class { v: int64; };
EOF

cat > "$TMP/m/imp.lyx" <<'EOF'
unit main;
import bib.ding;
fn main(): int64 {
  var d: Ding := new Ding();
  dispose d;
  return gDingSpur;
}
EOF
alle_ziele "Destroy einer importierten Klasse wird gerufen" "imp.lyx" 31 "$TMP/m"

cat > "$TMP/m/basis.lyx" <<'EOF'
unit main;
import bib.ding;
type Abl = class extends Ding { w: int64; };
fn main(): int64 {
  var a: Abl := new Abl();
  dispose a;
  return gDingSpur;
}
EOF
alle_ziele "Destroy aus einer importierten Basisklasse wird gerufen" "basis.lyx" 31 "$TMP/m"

# 5 = nur der eigene; 31 = nur der geerbte; 36 = beide.
cat > "$TMP/m/eigen.lyx" <<'EOF'
unit main;
import bib.ding;
type Abl = class extends Ding { w: int64;
  pub fn Destroy() { gDingSpur := gDingSpur + 5; } };
fn main(): int64 {
  var a: Abl := new Abl();
  dispose a;
  return gDingSpur;
}
EOF
alle_ziele "der eigene Destruktor gewinnt gegen den importierten" "eigen.lyx" 5 "$TMP/m"

# Die andere Seite: "nicht entscheidbar" darf nicht heissen "es MUSS einen
# geben". Eine importierte Klasse ohne Destruktor uebersetzt und laeuft — die
# laute Meldung des Lowerers gilt nur fuer den Vermerk 1.
cat > "$TMP/m/leer.lyx" <<'EOF'
unit main;
import bib.ding;
fn main(): int64 {
  var l: Leer := new Leer();
  l.v := 9;
  var r: int64 := l.v;   // #3387: vor dispose lesen -- der Block geht in die Freiliste, das erste Wort ist dann das Folgewort
  dispose l;
  return r + gDingSpur;
}
EOF
alle_ziele "importierte Klasse ohne Destruktor laeuft durch, nichts wird gerufen" "leer.lyx" 9 "$TMP/m"

echo
echo "--- #2059: der Operand ist kein lokal deklarierter Bezeichner ---"
#
# sema vermerkte einen Destruktor nur fuer einen Bezeichner mit einer
# `var`-Deklaration. Alles andere fiel auf 0 = "hat keinen", und der
# Destruktor lief auf KEINEM Ziel. Seit #2059 ist das "nicht entscheidbar" (2),
# und die Codewege bestimmen die Klasse selbst.
#
# Jeder Fall gibt `gSpur + 40` zurueck: 41 = der Destruktor lief genau einmal.
KD='var gSpur: int64 := 0;
var gMach: int64 := 0;
type K = class { v: int64;
  pub fn Destroy() { gSpur := gSpur + 1; } };
type H = class { k: K;
  pub fn Raus() { dispose self.k; } };
fn mach(): K { gMach := gMach + 1; return new K(); }
'
fall2059() {  # $1 Beschreibung, $2 Datei-Suffix, $3 zusaetzliche Deklarationen, $4 Rumpf von main, $5 Soll
  printf 'unit main;\n%s%s\nfn main(): int64 {\n%s\n}\n' "$KD" "$3" "$4" > "$TMP/d2059_$2.lyx"
  alle_ziele "$1" "$TMP/d2059_$2.lyx" "$5"
}
fall2059 "dispose auf einem PARAMETER" param \
  'fn weg(k: K) { dispose k; }' \
  '  var k: K := new K(); weg(k); return gSpur + 40;' 41
fall2059 "dispose auf einem FELD (h.k)" feld '' \
  '  var h: H := new H(); h.k := new K(); dispose h.k; return gSpur + 40;' 41
fall2059 "dispose auf self.k in einer Methode" selbst '' \
  '  var h: H := new H(); h.k := new K(); h.Raus(); return gSpur + 40;' 41
# Der Aufruf darf dabei nur EINMAL laufen: einmal fuer das Objekt, nicht noch
# einmal fuer die Typbestimmung. 10 * Aufrufe + Destruktorlaeufe = 11.
fall2059 "dispose auf einem Aufrufergebnis: mach() einmal, Destroy einmal" aufruf '' \
  '  dispose mach(); return gMach * 10 + gSpur;' 11
fall2059 "dispose auf einer Modulvariablen (ging schon vorher)" modul \
  'var gk: K;' \
  '  gk := new K(); dispose gk; return gSpur + 40;' 41

# GEGENPROBE: "nicht entscheidbar" darf nicht heissen "es MUSS einen geben".
# Ein Parameter einer Klasse ohne Destruktor und ein Zahlen- bzw.
# Zeigeroperand laufen durch, ohne dass etwas gerufen wird.
fall2059 "Parameter einer Klasse ohne Destruktor: nichts wird gerufen" ohne \
  'type N = class { w: int64; };
fn weg(n: N) { dispose n; }' \
  '  var n: N := new N(); weg(n); return gSpur + 40;' 40
fall2059 "dispose auf int64 und pchar: nichts wird gerufen" zahl '' \
  '  var p: int64 := 5; dispose p; var t: pchar := "x"; dispose t; return gSpur + 40;' 40

# Und die Kombination mit #2056: ein Parameter, dessen Klasse in einem anderen
# Modul steht.
cat > "$TMP/m/par2059.lyx" <<'EOF'
unit main;
import bib.ding;
fn weg(d: Ding) { dispose d; }
fn main(): int64 {
  var d: Ding := new Ding();
  weg(d);
  return gDingSpur;
}
EOF
alle_ziele "Parameter einer importierten Klasse" "par2059.lyx" 31 "$TMP/m"

echo
echo "--- #4069: virtueller Destruktor bindet nach der LAUFZEITklasse ---"
#
# Vor dem Fix rief `dispose` die Fassung des statischen Typs: rc 6 statt 103.
cat > "$TMP/virt.lyx" <<'EOF'
unit main;
var z: int64 := 0;
type K = class { w: int64; virtual fn Destroy() { z := z + self.w; } };
type K2 = class extends K { x: int64; override fn Destroy() { z := z + 100; } };
fn main(): int64 {
  var k: K := new K2(); k.w := 3; dispose k;
  var k0: K := new K(); k0.w := 3; dispose k0;
  return z;
}
EOF
alle_ziele "virtuell ueber Basisreferenz" "$TMP/virt.lyx" 103

# Drei Stufen, die mittlere ohne eigene Fassung; Operand ist Parameter und Feld.
cat > "$TMP/virt3.lyx" <<'EOF'
unit main;
var z: int64 := 0;
type A = class { virtual fn Destroy() { z := z + 1; } };
type B = class extends A { override fn Destroy() { z := z + 10; } };
type C = class extends B { };
type D = class extends C { override fn Destroy() { z := z + 100; } };
type H = class { k: A; };
fn weg(a: A) { dispose a; }
fn main(): int64 {
  weg(new C());
  var h: H := new H(); h.k := new D(); dispose h.k;
  weg(new A());
  return z;
}
EOF
alle_ziele "Stufen, Parameter und Feld" "$TMP/virt3.lyx" 111

# Klassen aus einer importierten Unit.
mkdir -p "$TMP/v"
cat > "$TMP/v/vdinge.lyx" <<'EOF'
unit vdinge;
pub var spur: int64 := 0;
pub type Basis = class { pub virtual fn Destroy() { spur := 3; } };
pub type Abl = class extends Basis { pub override fn Destroy() { spur := 5; } };
pub fn mach(): Basis { return new Abl(); }
pub fn lies(): int64 { return spur; }
EOF
cat > "$TMP/v/m.lyx" <<'EOF'
import vdinge;
fn main(): int64 { var b: Basis := mach(); dispose b; return lies(); }
EOF
alle_ziele "virtuell aus importierter Unit" "m.lyx" 5 "$TMP/v"

# Null hat keine VMT: Destroy ohne `self`-Zugriff laeuft wie bisher.
cat > "$TMP/nul.lyx" <<'EOF'
unit main;
var z: int64 := 0;
type K = class { virtual fn Destroy() { z := z + 1; } };
fn main(): int64 { var k: K? := null; dispose k; return z + 40; }
EOF
alle_ziele "virtuell, dispose auf null" "$TMP/nul.lyx" 41

# Gegenseite: ohne `virtual` bleibt es beim statischen Typ.
cat > "$TMP/stat.lyx" <<'EOF'
unit main;
var z: int64 := 0;
type K = class { w: int64; fn Destroy() { z := 3; } };
type K2 = class extends K { fn Destroy() { z := 5; } };
fn main(): int64 { var k: K := new K2(); dispose k; return z; }
EOF
alle_ziele "nicht virtuell bindet statisch" "$TMP/stat.lyx" 3

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
