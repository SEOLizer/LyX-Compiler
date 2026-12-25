#!/usr/bin/env bash
# tests/flight_crit_luecken_tanz3_test.sh — die Sicherheitsattribute melden,
# was sie nicht halten (#2925, #2926, #2927, #2928, #2929, #2913, #2942, #2938).
#
# Acht Befunde, eine Familie: ueberall tat ein Safety-Mittel etwas Plausibles,
# statt zu melden.
#
#   #2925  Methodenaufruf unter @flight_crit wurde nicht verfolgt.
#   #2926  Ueber die Unit-Grenze zeigte SymNodeIdx in einen fremden Baum; der
#          Rumpf wurde nie gesehen und die vorgesehene Meldung nie erreicht.
#   #2927  Besuchsliste bei 512 still zu Ende -- und weil sie der einzige
#          Zyklusschutz ist, starb lyxc ab 511 Funktionen mit SIGSEGV.
#   #2928  Heap-Verbot war eine unvollstaendige Namensliste.
#   #2929  Panikmeldung nannte @flight_crit auch ausserhalb, mit leerem Namen.
#   #2913  @flight_crit/@redundant waren auf arm64/riscv/lyxos stille
#          Nicht-Operationen.
#   #2942  @cpu im Rumpf wirkte programmweit und wurde nie zurueckgenommen.
#   #2938  Canary-Abbruch endete mit Exit 1 wie ein gewoehnlicher Fehlschlag.
#
# Jede Verschaerfung wird BEIDSEITIG gemessen: dass der Fall jetzt gemeldet
# wird, und dass der erlaubte Nachbarfall weiter durchgeht. Ein Test, der nur
# die Meldung prueft, waere auch von einer viel zu weiten Regel erfuellt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

# Uebersetzt. Die Ausgabe landet in $TMP/ub.log, der RUECKGABEWERT in $UBRC.
#
# Bewusst NICHT ueber eine Kommandoersetzung: die laeuft in einer Subshell, und
# ein dort gesetztes $UBRC ist in der Elternshell nicht sichtbar -- der Test
# las dann rc=0 fuer einen Lauf, der abgewiesen wurde. Derselbe Fehler wie
# "rc hinter einer Pipe ist der falsche", nur eine Ebene tiefer.
uebersetze() { # $1 Quelle, $2.. zusaetzliche Schalter
  local q="$1"; shift
  ( cd "$ROOT" && ulimit -v 4194304; timeout 300 "$LYXC" --std-path="$ROOT" "$@" "$q" -o "$TMP/a.bin" ) > "$TMP/ub.log" 2>&1
  UBRC=$?
  cat "$TMP/ub.log"
}

quelle() { cat > "$TMP/p.lyx"; }

# Erwartet eine Meldung, die ein Muster enthaelt.
meldet() { # $1 Name, $2 Muster
  uebersetze "$TMP/p.lyx" > /dev/null
  if [ "$UBRC" -ge 128 ]; then no "$1" "lyxc rc=$UBRC (Signal $((UBRC - 128)))"; return; fi
  if grep -qi -- "$2" "$TMP/ub.log"; then ok "$1"
  else no "$1" "Muster '$2' fehlt (rc=$UBRC): $(grep -im1 error "$TMP/ub.log" | cut -c1-90)"; fi
}

# Erwartet KEINE Beanstandung (der erlaubte Nachbarfall).
geht_durch() { # $1 Name
  uebersetze "$TMP/p.lyx" > /dev/null
  if [ "$UBRC" -eq 0 ]; then ok "$1"
  else no "$1" "abgewiesen (rc=$UBRC): $(grep -im1 error "$TMP/ub.log" | cut -c1-90)"; fi
}

# ------------------------------------------------------------------ #2925
quelle <<'LYX'
unit main;
import std.io;
type Regler = class {
  wert: int64;
  fn Create(): void { }
  fn helfer(): int64 { return mmap(0, 4096, 3, 34, 0 - 1, 0); }
  @flight_crit
  fn zyklus(): int64 { return self.helfer(); }
};
@flight_crit
fn frei(r: Regler): int64 { return r.helfer(); }
fn main(): int64 { var r: Regler := new Regler(); PrintLn(r.zyklus()); PrintLn(frei(r)); return 0; }
LYX
meldet "#2925: Methodenaufruf wird verfolgt (self. und obj.)" "Speicheranforderung in einer Funktion, die aus einer @flight_crit-Funktion gerufen wird"

# Gegenseite: eine Methode OHNE Allokation bleibt erlaubt. Ohne diese Haelfte
# waere der Test auch von "jeder Methodenaufruf ist verboten" erfuellt.
quelle <<'LYX'
unit main;
import std.io;
type R = class {
  w: int64;
  fn Create(): void { }
  fn rechne(x: int64): int64 { return x * 2; }
  @flight_crit
  fn zyklus(): int64 { return self.rechne(21); }
};
fn main(): int64 { var r: R := new R(); PrintLn(r.zyklus()); return 0; }
LYX
geht_durch "#2925: Methode ohne Speicheranforderung bleibt erlaubt"

# ------------------------------------------------------------------ #2926
mkdir -p "$TMP/u"
cat > "$TMP/u/fclib.lyx" <<'LYX'
unit fclib;
pub fn libhelfer(): int64 { return mmap(0, 4096, 3, 34, 0 - 1, 0); }
LYX
cat > "$TMP/u/s.lyx" <<'LYX'
unit main;
import std.io;
import fclib;
@flight_crit
fn zyklus(): int64 { return libhelfer(); }
fn main(): int64 { PrintLn(zyklus()); return 0; }
LYX
out=$( (cd "$TMP/u" && ulimit -v 4194304; timeout 300 "$LYXC" --std-path="$ROOT" -I . s.lyx -o "$TMP/s.bin" 2>&1) ); rc=$?
if printf '%s' "$out" | grep -qi "liegt in einer anderen Unit"; then
  ok "#2926: Aufruf ueber die Unit-Grenze wird gemeldet"
else
  no "#2926: Aufruf ueber die Unit-Grenze wird gemeldet" "rc=$rc, $(printf '%s' "$out" | grep -im1 error | cut -c1-90)"
fi

# ------------------------------------------------------------------ #2927
# Der Deckel von 512 war zugleich der Zyklusschutz. 600 Funktionen plus eine
# gegenseitige Rekursion haben lyxc mit SIGSEGV beendet; gemessen lag die
# Schwelle bei 511. Geprueft wird die WIRKUNG (Uebersetzung laeuft durch),
# nicht die Zahl.
{
  echo "unit main;"
  echo "import std.io;"
  i=0; while [ "$i" -lt 600 ]; do echo "fn h$i(): int64 { return 0; }"; i=$((i+1)); done
  echo 'fn a(n: int64): int64 { if (n <= 0) { return 0; } return b(n - 1); }'
  echo 'fn b(n: int64): int64 { if (n <= 0) { return 0; } return a(n - 1); }'
  echo '@flight_crit'
  printf 'fn zyklus(): int64 { return '
  i=0; while [ "$i" -lt 600 ]; do printf 'h%d() + ' "$i"; i=$((i+1)); done
  echo 'a(3); }'
  echo 'fn main(): int64 { PrintLn(zyklus()); return 0; }'
} > "$TMP/p.lyx"
uebersetze "$TMP/p.lyx" > /dev/null
if [ "$UBRC" -eq 0 ]; then
  ok "#2927: 600 Funktionen und eine gegenseitige Rekursion uebersetzen"
else
  no "#2927: 600 Funktionen und eine gegenseitige Rekursion uebersetzen" \
     "rc=$UBRC$([ "$UBRC" -ge 128 ] && echo " (Signal $((UBRC - 128)))")"
fi

# ------------------------------------------------------------------ #2928
# Je Name EINZELN, wie im Issue verlangt. Alle sechs sind am Erzeugnis
# nachgemessen (eigene Syscall-Bytefolge bzw. mmap im Rumpf des
# Laufzeithelfers in data/core.lyx), nicht aus der Doku uebernommen.
for fall in \
  'FileReadAll|var x: int64 := FileReadAll("/etc/hostname"c) as int64;' \
  'StrSplit|var x: int64 := StrSplit("a,b"c, ","c) as int64;' \
  'sys_memfd_create|var x: int64 := sys_memfd_create("x"c, 0);' \
  'sys_mremap|var x: int64 := sys_mremap(0, 4096, 8192, 0, 0);' \
  'sys_shmat|var x: int64 := sys_shmat(0, 0, 0);'
do
  nm="${fall%%|*}"; rumpf="${fall#*|}"
  { echo "unit main;"; echo "import std.io;"; echo "@flight_crit";
    echo "fn f(): int64 { $rumpf return 0; }";
    echo "fn main(): int64 { return f(); }"; } > "$TMP/p.lyx"
  meldet "#2928: $nm wird als Speicheranforderung gemeldet" "Speicheranforderung unter @flight_crit nicht erlaubt"
done
quelle <<'LYX'
unit main;
import std.io;
@flight_crit
fn f(a: int64[]): int64 { push(a, 7); return 0; }
fn main(): int64 { var a: int64[] := []; return f(a); }
LYX
meldet "#2928: push wird als Speicheranforderung gemeldet" "Speicheranforderung unter @flight_crit nicht erlaubt"

# Gegenseite: die nachgemessen harmlosen Namen bleiben erlaubt. Sonst waere der
# Test auch von einer Liste erfuellt, die einfach jeden Aufruf verbietet.
quelle <<'LYX'
unit main;
import std.io;
@flight_crit
fn f(): int64 {
  var p: int64 := GetArgV();
  var s: pchar := StrAppendStr("a"c, "b"c);
  var v: int64 := peek64(0);
  return 0;
}
fn main(): int64 { return f(); }
LYX
geht_durch "#2928: GetArgV, StrAppendStr und peek64 bleiben erlaubt"

# ------------------------------------------------------------------ #2929
# Panik AUSSERHALB einer @flight_crit-Funktion nennt das Attribut nicht mehr.
quelle <<'LYX'
unit main;
import std.io;
@flight_crit
fn gesichert(a: f64): f64 { return a + 1.0; }
fn ungesichert(a: int64, b: int64): int64 { return a / b; }
fn main(): int64 { PrintFloat(gesichert(1.0)); PrintLn(ungesichert(1, 0)); return 0; }
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ]; then
  aus=$( (ulimit -v 2097152; timeout 20 "$TMP/a.bin") 2>&1 ); rc=$?
  if printf '%s' "$aus" | grep -q 'panic: FPU-Ausnahme (NaN/Inf oder Division durch 0)$' \
     && ! printf '%s' "$aus" | grep -q '@flight_crit'; then
    ok "#2929: Panik ausserhalb nennt @flight_crit nicht (rc=$rc)"
  else
    no "#2929: Panik ausserhalb nennt @flight_crit nicht" "rc=$rc, Ausgabe: $(printf '%s' "$aus" | tr '\n' ' ' | cut -c1-90)"
  fi
else
  no "#2929: Testprogramm uebersetzt" "rc=$UBRC"
fi

# Gegenseite: INNERHALB nennt sie weiterhin Attribut UND Funktionsnamen.
quelle <<'LYX'
unit main;
import std.io;
@flight_crit
fn regel(a: int64, b: int64): int64 { return a / b; }
fn main(): int64 { PrintLn(regel(1, 0)); return 0; }
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ]; then
  aus=$( (ulimit -v 2097152; timeout 20 "$TMP/a.bin") 2>&1 ); rc=$?
  if printf '%s' "$aus" | grep -q "unter @flight_crit in \`regel\`" && [ "$rc" -eq 134 ]; then
    ok "#2929: Panik innerhalb nennt Attribut und Namen (rc=$rc)"
  else
    no "#2929: Panik innerhalb nennt Attribut und Namen" "rc=$rc, Ausgabe: $(printf '%s' "$aus" | tr '\n' ' ' | cut -c1-90)"
  fi
else
  no "#2929: Gegenprobe uebersetzt" "rc=$UBRC"
fi

# ------------------------------------------------------------------ #2913
quelle <<'LYX'
unit main;
@flight_crit
fn regel(a: f64): f64 { return a + 1.0; }
fn main(): int64 { var r: f64 := regel(1.0); return 0; }
LYX
for ziel in arm64 riscv lyxos; do
  uebersetze "$TMP/p.lyx" "--target=$ziel" > /dev/null
  if [ "$UBRC" -ne 0 ] && grep -qi "@flight_crit ist auf diesem Ziel nicht umgesetzt" "$TMP/ub.log"; then
    ok "#2913: @flight_crit auf --target=$ziel wird abgewiesen"
  else
    no "#2913: @flight_crit auf --target=$ziel wird abgewiesen" "rc=$UBRC, $(grep -im1 error "$TMP/ub.log" | cut -c1-70)"
  fi
done
# Gegenseite: auf x86-64 entsteht weiterhin ein Erzeugnis.
uebersetze "$TMP/p.lyx" "--target=linux" > /dev/null
if [ "$UBRC" -eq 0 ] && [ -f "$TMP/a.bin" ]; then
  ok "#2913: @flight_crit auf x86-64 uebersetzt weiterhin"
else
  no "#2913: @flight_crit auf x86-64 uebersetzt weiterhin" "rc=$UBRC"
fi
# Dasselbe fuer @redundant -- die beiden sind dieselbe Aufzaehlung.
quelle <<'LYX'
unit main;
import std.io;
fn main(): int64 {
  @redundant var z: int64 := 7;
  PrintLn(z);
  return 0;
}
LYX
# IR-Voter: @redundant-LOCALS sind auf arm64 umgesetzt (Voter in ir_lower) -- die
# Luecke ist geschlossen, also wird hier das Erzeugnis geprueft, nicht die Ablehnung.
# lyxos hat ihn seit #4021 ebenfalls; die Ablehnung bleibt fuer macos-arm64 (ohne Voter).
uebersetze "$TMP/p.lyx" "--target=arm64" > /dev/null
if [ "$UBRC" -eq 0 ] && [ -f "$TMP/a.bin" ]; then
  ok "IR-Voter: @redundant-Local auf --target=arm64 uebersetzt"
else
  no "IR-Voter: @redundant-Local auf --target=arm64 uebersetzt" "rc=$UBRC, $(grep -im1 error "$TMP/ub.log" | cut -c1-70)"
fi
uebersetze "$TMP/p.lyx" "--target=macos-arm64" > /dev/null
if [ "$UBRC" -ne 0 ] && grep -qi "@redundant ist auf diesem Ziel nicht umgesetzt" "$TMP/ub.log"; then
  ok "#2913: @redundant auf --target=macos-arm64 wird abgewiesen"
else
  no "#2913: @redundant auf --target=macos-arm64 wird abgewiesen" "rc=$UBRC, $(grep -im1 error "$TMP/ub.log" | cut -c1-70)"
fi
uebersetze "$TMP/p.lyx" "--target=linux" > /dev/null
if [ "$UBRC" -eq 0 ]; then ok "#2913: @redundant auf x86-64 uebersetzt weiterhin"
else no "#2913: @redundant auf x86-64 uebersetzt weiterhin" "rc=$UBRC"; fi

# ------------------------------------------------------------------ #2942
# Gemessen wird am ERZEUGNIS: `popcnt rax, rdi` ist F3 48 0F B8 C7, der andere
# Zweig eine Zaehlschleife. Eine Zusage im Rumpf gilt fuer diesen Rumpf.
bytes_popcnt() { xxd -p "$1" | tr -d '\n' | grep -o 'f3480fb8c7' | wc -l; }
quelle <<'LYX'
unit main;
fn fremd(): int64 { @cpu(sse4) return 0; }
fn zaehl(x: int64): int64 { return popcount(x); }
fn main(): int64 { return zaehl(7); }
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ]; then
  n="$(bytes_popcnt "$TMP/a.bin")"
  if [ "$n" -eq 0 ]; then ok "#2942: @cpu im fremden Rumpf wirkt nicht mehr programmweit"
  else no "#2942: @cpu im fremden Rumpf wirkt nicht mehr programmweit" "popcnt $n mal im Erzeugnis"; fi
else
  no "#2942: Testprogramm uebersetzt" "rc=$UBRC"
fi
# Gegenseite, zweimal: die eigene Zusage MUSS weiter wirken -- im Rumpf und an
# der Funktion. Ohne sie waere der Fix von "Merkmal abgeschaltet" nicht zu
# unterscheiden.
quelle <<'LYX'
unit main;
fn zaehl(x: int64): int64 { @cpu(sse4) return popcount(x); }
fn main(): int64 { return zaehl(7); }
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ] && [ "$(bytes_popcnt "$TMP/a.bin")" -ge 1 ]; then
  ok "#2942: @cpu im EIGENEN Rumpf wirkt weiterhin"
else
  no "#2942: @cpu im EIGENEN Rumpf wirkt weiterhin" "rc=$UBRC, popcnt $(bytes_popcnt "$TMP/a.bin" 2>/dev/null)"
fi
quelle <<'LYX'
unit main;
@cpu(sse4)
fn zaehl(x: int64): int64 { return popcount(x); }
fn main(): int64 { return zaehl(7); }
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ] && [ "$(bytes_popcnt "$TMP/a.bin")" -ge 1 ]; then
  ok "#2942: @cpu an der Funktion wirkt weiterhin"
else
  no "#2942: @cpu an der Funktion wirkt weiterhin" "rc=$UBRC, popcnt $(bytes_popcnt "$TMP/a.bin" 2>/dev/null)"
fi

# ------------------------------------------------------------------ #2938
# Gemessen wird der RUECKGABEWERT, nicht nur der Meldungstext: 134 wie panic
# (128 + SIGABRT), damit ein Wachprozess den Vorfall von einem Bedienfehler
# unterscheiden kann.
quelle <<'LYX'
unit main;
import std.io;
fn schreib(p: int64, n: int64): int64 {
  var i: int64 := 0;
  while i < n { poke64(p + 16 + i * 8, 0 - 1); i := i + 1; }
  return i;
}
fn ueberlauf(n: int64): int64 {
  var f: int64[2];
  f[0] := 5;
  return schreib(@f, n);
}
fn main(): int64 {
  PrintStr("start\n"c);
  PrintInt(ueberlauf(3)); PrintStr("\n"c);
  return 0;
}
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ]; then
  aus=$( (ulimit -v 2097152; timeout 20 "$TMP/a.bin") 2>&1 ); rc=$?
  if [ "$rc" -eq 134 ] && printf '%s' "$aus" | grep -q 'stack smashing detected'; then
    ok "#2938: Canary-Abbruch endet mit 134 und meldet weiterhin"
  else
    no "#2938: Canary-Abbruch endet mit 134" "rc=$rc, Ausgabe: $(printf '%s' "$aus" | tr '\n' ' ' | cut -c1-70)"
  fi
else
  no "#2938: Testprogramm uebersetzt" "rc=$UBRC"
fi
# Gegenseite: ein gewoehnlicher Fehlschlag traegt weiterhin seine eigene Zahl.
quelle <<'LYX'
unit main;
import std.io;
fn main(): int64 { PrintStr("x\n"c); return 1; }
LYX
if uebersetze "$TMP/p.lyx" >/dev/null && [ "$UBRC" -eq 0 ]; then
  (ulimit -v 2097152; timeout 20 "$TMP/a.bin") >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 1 ]; then ok "#2938: gewoehnlicher Fehlschlag bleibt 1"
  else no "#2938: gewoehnlicher Fehlschlag bleibt 1" "rc=$rc"; fi
else
  no "#2938: Gegenprobe uebersetzt" "rc=$UBRC"
fi

echo "----"
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
