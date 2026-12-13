#!/bin/bash
# #2983, #3003, #3053 -- sema-Pruefungen ueber die Unit-Grenze.
#
# Drei Pruefungen galten nur fuer Namen der EIGENEN Uebersetzungseinheit und
# fielen still aus, sobald etwas importiert war -- also fuer praktisch die
# ganze stdlib. Gemeinsame Ursache in allen drei Faellen: der Weg zur Antwort
# fuehrt ueber SymNodeIdx, und der Index ist modul-relativ; ueber die Grenze
# wird er entwertet, und der uebrig gebliebene Zweig sagte "kein Befund".
#
# Dieser Test misst beide Seiten. Eine Pruefung, die nur zeigt, dass der
# falsche Fall gemeldet wird, waere auch von einer viel zu scharfen Fassung
# erfuellt; deshalb steht neben jedem Fehlerfall der richtige, der weiterhin
# durchgehen MUSS.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="${TMPDIR:-/tmp}/sema_unitgrenze_2983.$$"
mkdir -p "$TMP" || exit 1
trap 'rm -rf "$TMP"' EXIT

PASS=0; FAIL=0
pruef() {   # pruef <name> <erwartung: melden|still> <datei>
  local name="$1" erwartung="$2" datei="$3"
  local aus rc
  aus="$($LYXC --std-path=. -I"$TMP" "$datei" -o "$TMP/out.bin" 2>&1)"
  rc=$?
  if [ "$erwartung" = "melden" ]; then
    if [ $rc -ne 0 ] && printf '%s' "$aus" | grep -qi "error"; then
      PASS=$((PASS+1)); echo "PASS $name (gemeldet)"
    else
      FAIL=$((FAIL+1)); echo "FAIL $name -- keine Meldung, rc=$rc"
    fi
  else
    if [ $rc -eq 0 ]; then
      PASS=$((PASS+1)); echo "PASS $name (uebersetzt)"
    else
      FAIL=$((FAIL+1)); echo "FAIL $name -- unerwartete Meldung: $(printf '%s' "$aus" | head -2)"
    fi
  fi
}

# ── #2983: void-Aufruf ueber die Unit-Grenze ────────────────────────────────
# BufferFill ist `pub fn ...: void` in std/buffer.lyx. Die Zuweisung an eine
# int64 liefert den Inhalt des Rueckgaberegisters -- eine 0, die der Aufrufer
# fuer ein Ergebnis haelt.
cat > "$TMP/void_import.lyx" <<'EOF'
unit main;
import std.buffer;
import std.alloc;
fn main(): int64 {
  var s: int64 := alloc(32);
  var rc: int64 := BufferFill(s as pchar, 8, 65);
  return rc;
}
EOF
pruef "2983_void_importiert_init" melden "$TMP/void_import.lyx"

cat > "$TMP/void_import_zuweisung.lyx" <<'EOF'
unit main;
import std.buffer;
import std.alloc;
fn main(): int64 {
  var s: int64 := alloc(32);
  var x: int64 := 4711;
  x := BufferFill(s as pchar, 8, 65);
  return x;
}
EOF
pruef "2983_void_importiert_zuweisung" melden "$TMP/void_import_zuweisung.lyx"

# Gegenseite: der void-Aufruf als ANWEISUNG ist voellig richtig und muss
# weiterhin durchgehen -- sonst waere die halbe stdlib unbenutzbar.
cat > "$TMP/void_anweisung.lyx" <<'EOF'
unit main;
import std.buffer;
import std.alloc;
fn main(): int64 {
  var s: int64 := alloc(32);
  BufferFill(s as pchar, 8, 65);
  return 0;
}
EOF
pruef "2983_void_als_anweisung_ok" still "$TMP/void_anweisung.lyx"

# Gegenseite: eine importierte Funktion MIT Rueckgabewert bleibt zuweisbar.
cat > "$TMP/nichtvoid.lyx" <<'EOF'
unit main;
import std.string;
fn main(): int64 {
  var n: int64 := StrLen("abc"c);
  if (n != 3) { return 1; }
  return 0;
}
EOF
pruef "2983_nichtvoid_importiert_ok" still "$TMP/nichtvoid.lyx"

# ── #3003: ueberzaehlige Argumente an einem Builtin ─────────────────────────
cat > "$TMP/zuviel_strlen.lyx" <<'EOF'
unit main;
import std.string;
fn main(): int64 { return StrLen("abc"c, 7, 9); }
EOF
pruef "3003_zuviele_strlen" melden "$TMP/zuviel_strlen.lyx"

cat > "$TMP/zuviel_peek.lyx" <<'EOF'
unit main;
fn main(): int64 { return peek8(0, 1, 2); }
EOF
pruef "3003_zuviele_peek8" melden "$TMP/zuviel_peek.lyx"

cat > "$TMP/zuviel_poke.lyx" <<'EOF'
unit main;
import std.alloc;
fn main(): int64 {
  var s: int64 := alloc(32);
  poke64(s, 1, 2);
  return 0;
}
EOF
pruef "3003_zuviele_poke64" melden "$TMP/zuviel_poke.lyx"

# Gegenseite 1: die richtige Stelligkeit bleibt richtig.
cat > "$TMP/richtig_stellig.lyx" <<'EOF'
unit main;
import std.string;
import std.alloc;
fn main(): int64 {
  var s: int64 := alloc(32);
  poke64(s, 42);
  if (peek64(s) != 42) { return 1; }
  if (StrLen("abc"c) != 3) { return 2; }
  if (StrCharAt("abc"c, 1) != 98) { return 3; }
  return 0;
}
EOF
pruef "3003_richtige_stelligkeit_ok" still "$TMP/richtig_stellig.lyx"

# Gegenseite 2: der Namensraum ist flach. `StrCopy` gibt es als Builtin mit
# EINEM Argument und als Funktion in src/std/string.lyx mit ZWEIEN -- beide
# Formen sind Bestand. Eine Obergrenze, die das uebersieht, meldet richtige
# Aufrufe; genau daran haengt die Bedingung _nameTraegtStelligkeit.
cat > "$TMP/doppelname.lyx" <<'EOF'
unit main;
import std.string;
fn main(): int64 {
  var a: int64 := StrCopy("abc"c);
  var b: int64 := StrCopy("abc"c, 3);
  if (a == 0 || b == 0) { return 1; }
  return 0;
}
EOF
pruef "3003_doppelname_zweistellig_ok" still "$TMP/doppelname.lyx"

# Gegenseite 3: die Gegenrichtung (zu wenige) darf nicht verloren gegangen
# sein -- sie ist die aeltere Pruefung und stand vor diesem Fix allein da.
cat > "$TMP/zuwenig.lyx" <<'EOF'
unit main;
fn main(): int64 { return peek64(); }
EOF
pruef "3003_zuwenige_bleibt" melden "$TMP/zuwenig.lyx"

# ── #3053: benannte Struct-Typen ueber die Unit-Grenze ──────────────────────
# Quat hat vier Felder, AVec3 drei; beide sind importiert. Vor dem Fix ging
# die Verwechslung stumm durch, und die Funktion las q.w als a.x.
cat > "$TMP/quat_als_avec.lyx" <<'EOF'
unit main;
import std.quat;
import std.astro.state;
fn main(): int64 {
  var q: Quat := QuatIdentity();
  var a: AVec3 := q;
  return 0;
}
EOF
pruef "3053_quat_als_avec3_init" melden "$TMP/quat_als_avec.lyx"

cat > "$TMP/quat_als_avec_arg.lyx" <<'EOF'
unit main;
import std.quat;
import std.astro.state;
fn nimmtAVec(a: AVec3): f64 { return a.x; }
fn main(): int64 {
  var q: Quat := QuatIdentity();
  if (nimmtAVec(q) > 0.0) { return 1; }
  return 0;
}
EOF
pruef "3053_quat_als_avec3_argument" melden "$TMP/quat_als_avec_arg.lyx"

# Gegenseite 1: derselbe importierte Typ bleibt zuweisbar.
cat > "$TMP/gleicher_typ.lyx" <<'EOF'
unit main;
import std.astro.state;
fn nimmtAVec(a: AVec3): f64 { return a.x; }
fn main(): int64 {
  var a: AVec3;
  a.x := 1.0; a.y := 2.0; a.z := 3.0;
  var b: AVec3 := a;
  if (nimmtAVec(b) != 1.0) { return 1; }
  return 0;
}
EOF
pruef "3053_gleicher_importierter_typ_ok" still "$TMP/gleicher_typ.lyx"

# Gegenseite 2: VERERBUNG ueber die Unit-Grenze. Ein Kind darf ueberall dort
# stehen, wo der Elternteil verlangt ist -- auch wenn beide importiert sind.
# Das ist die Gegenprobe zu _extRecord: ohne den abgeschriebenen Elternnamen
# waere diese Zuweisung faelschlich gemeldet worden.
cat > "$TMP/vererbt.lyx" <<'EOF'
unit vererbt;
pub type Tier = class {
  alter: int64;
  pub fn Alter(): int64 { return self.alter; }
};
pub type Hund = class extends Tier {
  pub fn Bellt(): int64 { return 1; }
};
pub type Katze = class extends Tier {
};
EOF
cat > "$TMP/kind_als_eltern.lyx" <<'EOF'
unit main;
import vererbt;
fn nimmtTier(t: Tier): int64 { return t.Alter(); }
fn main(): int64 {
  var h: Hund := new Hund();
  return nimmtTier(h);
}
EOF
pruef "3053_kind_als_elternteil_ok" still "$TMP/kind_als_eltern.lyx"

# Gegenseite 3: die Gegenrichtung NICHT -- ein Tier ist kein Hund.
cat > "$TMP/eltern_als_kind.lyx" <<'EOF'
unit main;
import vererbt;
fn nimmtHund(h: Hund): int64 { return h.Bellt(); }
fn main(): int64 {
  var t: Tier := new Tier();
  return nimmtHund(t);
}
EOF
pruef "3053_elternteil_als_kind_gemeldet" melden "$TMP/eltern_als_kind.lyx"

# Gegenseite 4: Geschwister auch nicht -- gemeinsamer Elternteil genuegt
# nicht. Ohne diesen Fall waere eine Fassung gruen, die bei jedem Typ mit
# Elternteil aufgibt.
cat > "$TMP/geschwister.lyx" <<'EOF'
unit main;
import vererbt;
fn nimmtKatze(k: Katze): int64 { return k.Alter(); }
fn main(): int64 {
  var h: Hund := new Hund();
  return nimmtKatze(h);
}
EOF
pruef "3053_geschwister_gemeldet" melden "$TMP/geschwister.lyx"

# Gegenseite 5: ein ausdruecklicher Cast bleibt die Umgehung.
cat > "$TMP/cast.lyx" <<'EOF'
unit main;
import std.quat;
import std.astro.state;
fn main(): int64 {
  var q: Quat := QuatIdentity();
  var a: AVec3 := q as AVec3;
  return 0;
}
EOF
pruef "3053_cast_bleibt_erlaubt" still "$TMP/cast.lyx"

echo ""
echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
