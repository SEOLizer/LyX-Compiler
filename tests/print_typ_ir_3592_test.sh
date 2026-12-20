#!/usr/bin/env bash
# tests/print_typ_ir_3592_test.sh — #3592, #3593, #3594, #3569, #3624.
#
# Gemeinsame Wurzel der fuenf Meldungen: Print/PrintLn entscheidet die Druckart
# (Ganzzahl, pchar, f64, bool) an EINER Stelle je Ziel. Auf dem IR-Weg (arm64,
# riscv) gab es dafuer Herkuenfte, die nur ein Teil kannte:
#   - ein Local OHNE Typknoten (`var n := 5`, `var t := s`, Laufvariable
#     von `for ... to/downto`) -> "kann den Typ nicht bestimmen";
#   - `pchar + pchar` lief als ADDITION der Zeiger, nicht als Verkettung
#     (x86 verkettete) -> Absturz;
#   - `??` und Enum-Elemente (`Farbe.Rot`) und importierte Konstanten;
#   - `var s := new S()` ohne Klassentyp -> `s.m()` ohne Ziel.
# x86 druckte in den ersten beiden Faellen die ADRESSE als Zahl.
#
# GEPRUEFT WIRD DIE AUSGABE, nicht die Uebersetzung: jedes Programm laeuft auf
# x86-64, arm64 (qemu-aarch64) und riscv64 (qemu-riscv64) und muss Wort fuer
# Wort den erwarteten Text liefern. "Uebersetzt" waere kein Nachweis (CLAUDE.md).
# Vor dem Fix war jeder dieser Faelle rot: entweder die Meldung "kann den Typ
# nicht bestimmen", ein Absturz, oder eine Adresse statt des Textes.
#
# Ein Ziel ohne qemu wird als SKIP gemeldet, nicht als PASS.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0; SKIP=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Modul fuer den Import-Fall: CWD schlaegt --std-path, also im Testverzeichnis.
mkdir -p "$TMP/zzlib"
cat > "$TMP/zzlib/cons.lyx" <<'EOF'
pub con IC: int64 := 5;
pub con PC: pchar := "pc"c;
pub con BC: bool := true;
pub con FC: f64 := 2.5;
EOF
cat > "$TMP/zzlib/imp.lyx" <<'EOF'
pub type Imp = class {
  pub fn m(): pchar { return "imp"c; }
};
EOF

. "$ROOT/tests/lib/qemu.sh"

# fall NAME ERWARTET  -- das Programm steht in $TMP/prog.lyx
fall() {
  local name="$1" erwartet="$2" ziel lauf out rc
  for ziel in x86 arm64 riscv64; do
    local tflag="" runner=""
    case "$ziel" in
      arm64)   tflag="--target=arm64";   runner="$QEMU_ARM64" ;;
      riscv64) tflag="--target=riscv64"; runner="$QEMU_RISCV64" ;;
    esac
    if [ "$ziel" != x86 ] && [ -z "$runner" ]; then
      echo "SKIP $name/$ziel: qemu fehlt"; SKIP=$((SKIP+1)); continue
    fi
    rm -f "$TMP/prog.bin"
    ( cd "$TMP" && "$LYXC" --std-path="$ROOT" prog.lyx $tflag -o prog.bin ) >"$TMP/uebersetz.log" 2>&1
    if [ ! -x "$TMP/prog.bin" ]; then
      no "$name/$ziel" "uebersetzt nicht: $(grep -i -m1 'lyxc:\|error\|kann' "$TMP/uebersetz.log")"
      continue
    fi
    if [ -n "$runner" ]; then lauf=("$runner" "$TMP/prog.bin"); else lauf=("$TMP/prog.bin"); fi
    out="$(cd "$TMP" && timeout 10 "${lauf[@]}" 2>/dev/null)"; rc=$?
    if [ "$rc" -ne 0 ]; then
      no "$name/$ziel" "Lauf rc=$rc (Absturz oder Abbruch); Ausgabe: '$out'"
    elif [ "$out" != "$erwartet" ]; then
      no "$name/$ziel" "Ausgabe '$(echo "$out" | tr '\n' '|')' statt '$(echo "$erwartet" | tr '\n' '|')'"
    else
      ok "$name/$ziel"
    fi
  done
}

# --- #3592 / #3624: pchar-Verkettung und untypisierte pchar-Locals ------------
cat > "$TMP/prog.lyx" <<'EOF'
fn main(): int64 {
  var a: pchar := "ab"c;
  PrintLn(a + "x");
  var r: pchar := a + "y";
  PrintLn(r);
  return 0;
}
EOF
fall "3592-verkettung" "abx
aby"

cat > "$TMP/prog.lyx" <<'EOF'
fn main(): int64 {
  var s: pchar := "abc"c;
  var t := s;
  PrintLn(t);
  var u := "lit"c;
  PrintLn(u);
  return 0;
}
EOF
fall "3624-untypisiert-pchar" "abc
lit"

# --- #3593: untypisierte Ganzzahl, Laufvariable, Enum-Element, importierte Konstante
cat > "$TMP/prog.lyx" <<'EOF'
enum Farbe { Rot, Gruen, Blau }
fn main(): int64 {
  var n := 5;
  PrintLn(n + 1);
  for i in 3 downto 1 { PrintLn(i); }
  PrintLn(Farbe.Gruen);
  return 0;
}
EOF
fall "3593-ganzzahl-downto-enum" "6
3
2
1
1"

cat > "$TMP/prog.lyx" <<'EOF'
import zzlib.cons;
fn main(): int64 {
  PrintLn(IC);
  PrintLn(IC + 1);
  PrintLn(PC);
  PrintLn(BC);
  return 0;
}
EOF
fall "3593-importierte-konstante" "5
6
pc
true"

# --- #3593: importierte f64-Konstante, typisiert und untypisiert -----------------
cat > "$TMP/prog.lyx" <<'EOF'
import zzlib.cons;
fn main(): int64 {
  PrintLn(FC);
  var g := FC;
  PrintLn(g);
  return 0;
}
EOF
fall "3593-importierte-f64-konstante" "2.500000
2.500000"

# --- #3594: Methodenergebnis, Klasse ueber untypisiertes Local ------------------
cat > "$TMP/prog.lyx" <<'EOF'
type S = class {
  pub fn name(): pchar { return "hallo"c; }
};
fn main(): int64 {
  var s := new S();
  PrintLn(s.name());
  PrintLn(s.name() + "!"c);
  return 0;
}
EOF
fall "3594-methodenergebnis" "hallo
hallo!"

# Statische Methode auf dem Klassennamen: x86 gab die Adresse aus, arm64/riscv
# riefen sie mit Null-Empfaenger auf (falsches Ergebnis bzw. Absturz).
cat > "$TMP/prog.lyx" <<'EOF'
type S = class {
  pub static fn nm(): pchar { return "stat"c; }
  pub static fn k(): int64 { return 42; }
};
fn main(): int64 {
  PrintLn(S.nm());
  PrintLn(S.k());
  return 0;
}
EOF
fall "3594-statische-methode" "stat
42"

# Weitere Formen der Matrix (alle schon vorher korrekt, damit sie es bleiben):
# virtuelle Methode mit override ueber Basistyp, self.m() in einer Methode,
# Kette a.b.m(), Methode einer importierten Klasse (untypisiert), Methodenergebnis
# einer Funktion ohne Typ-Local.
cat > "$TMP/prog.lyx" <<'EOF'
type V = class { pub virtual fn name(): pchar { return "base"c; } };
type W = class extends V { pub override fn name(): pchar { return "over"c; } };
type S = class {
  pub fn a(): pchar { return "selfm"c; }
  pub fn b(): pchar { return self.a(); }
};
type In = class { pub fn m(): pchar { return "chain"c; } };
type Out = class { pub inner: In; pub fn g(): In { return new In(); } };
fn main(): int64 {
  var v: V := new W();
  PrintLn(v.name());
  var s := new S();
  PrintLn(s.b());
  var o := new Out();
  o.inner := new In();
  PrintLn(o.inner.m());
  PrintLn(o.g().m());
  return 0;
}
EOF
fall "3594-formen-matrix" "over
selfm
chain
chain"

cat > "$TMP/prog.lyx" <<'EOF'
import zzlib.imp;
fn main(): int64 {
  var i := new Imp();
  PrintLn(i.m());
  return 0;
}
EOF
fall "3594-importierte-klasse-untypisiert" "imp"

# --- #3569: `s ?? "leer"` mit pchar? ---------------------------------------------
cat > "$TMP/prog.lyx" <<'EOF'
fn main(): int64 {
  var s: pchar? := null;
  PrintLn(s ?? "leer");
  var t: pchar? := "da"c;
  PrintLn(t ?? "leer");
  return 0;
}
EOF
fall "3569-null-coalesce" "leer
da"

# --- Gegenprobe: Zeigerrechnung und Zahlen bleiben, was sie waren --------------
cat > "$TMP/prog.lyx" <<'EOF'
fn main(): int64 {
  var p: pchar := "abc"c;
  PrintLn(peek8(p + 1));
  var n: int64 := 7;
  PrintLn(n * 2);
  return 0;
}
EOF
fall "gegenprobe-zeiger-und-zahl" "98
14"

echo "--- $PASS PASS, $FAIL FAIL, $SKIP SKIP"
[ "$FAIL" -eq 0 ]
