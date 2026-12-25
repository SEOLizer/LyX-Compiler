#!/usr/bin/env bash
# tests/lyxref_test.sh — Referenzinterpreter Stufe 1 (#3466, #3467):
# die Sollwerte aus tests/differenz/ stimmen oder der Interpreter weist laut ab
# (rc 120); auf x86-64 und auf arm64 (qemu) gebaut, weil ein Compilerfehler
# sonst das Orakel selbst verfaelschte.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
. "$ROOT/tests/lib/lyxref.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# #4031: ein langsamer Bau darf nicht an der engen Frist der lyxc_guard scheitern.
printf '#!/bin/sh\nsleep 2\n' > "$TMP/traege"; chmod +x "$TMP/traege"
if (unset _LYXC_GUARD_ACTIVE; LYXC="$TMP/traege"; LYXC_TIMEOUT=1; . "$ROOT/tests/lib/lyxc_guard.sh"; LYXC_TIMEOUT=1 lyxref_bauen "$TMP/traege.aus") >/dev/null 2>&1
then ok "Bau-Frist ueber der lyxc_guard-Vorgabe"; else no "Bau-Frist ueber der lyxc_guard-Vorgabe"; fi

[ -n "$QEMU_ARM64" ] || { echo "FAIL qemu: arm64 wird gebraucht"; exit 1; }
lyxref_bauen "$TMP/x86" || exit 1
lyxref_bauen "$TMP/arm64" --target=arm64 || exit 1
# Mindestzahl ausgefuehrter Korpusprogramme: ein Interpreter, der alles
# abweist, waere sonst gruen.
MINDEST=30

# lauf ZIEL PROGRAMM [Schalter] -> $TMP/out, $TMP/err, rc
lauf() {
  local ziel="$1" emu="" frist=20; shift
  # arm64 = Interpreter unter qemu: 3563 (zwei ZlibCompress, seit #3995) braucht
  # dort 22-30 s bei Last 6 auf 8 Kernen, 162 s bei Last 21, nativ 2 s (#4031).
  [ "$ziel" = arm64 ] && { emu="$QEMU_ARM64"; frist=300; }
  (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 &&
    exec timeout $frist $emu "$TMP/$ziel" "$@" </dev/null >"$TMP/out" 2>"$TMP/err") 2>/dev/null
}

for ziel in x86 arm64; do
  gleich=0; ohne=0; falsch=0
  for src in "$ROOT"/tests/differenz/*.lyx; do
    b="${src%.lyx}"; flags=""; [ -f "$b.flags" ] && flags="$(cat "$b.flags")"
    soll=0; [ -f "$b.rc" ] && soll="$(tr -d '[:space:]' < "$b.rc")"
    serr=/dev/null; [ -f "$b.stderr" ] && serr="$b.stderr"
    lauf $ziel $flags "$src"; rc=$?
    if [ $rc = 120 ] && grep -q '^lyxref: nicht unterstuetzt' "$TMP/err"; then ohne=$((ohne+1))
    elif [ $rc = "$soll" ] && cmp -s "$TMP/out" "$b.expected" && cmp -s "$TMP/err" "$serr"; then gleich=$((gleich+1))
    else falsch=$((falsch+1)); echo "  $ziel ${b##*/}: rc=$rc (Soll $soll) $(head -c 200 "$TMP/err")"; fi
  done
  echo "--- $ziel: $gleich ausgefuehrt, $ohne nicht unterstuetzt, $falsch abweichend"
  if [ $falsch = 0 ] && [ $gleich -ge $MINDEST ]; then ok "$ziel: Korpus"; else no "$ziel: Korpus"; fi
done

# fall NAME RC STDERR-TEIL QUELLE [Schalter]
fall() {
  local name="$1" soll="$2" teil="$3"; printf '%s\n' "$4" > "$TMP/f.lyx"; shift 4
  lauf x86 --std-path="$ROOT" "$@" "$TMP/f.lyx"; local rc=$?
  if [ $rc = "$soll" ] && { [ -z "$teil" ] || grep -qF -- "$teil" "$TMP/err"; }; then ok "$name"
  else no "$name: rc=$rc (Soll $soll) $(head -c 200 "$TMP/err")"; fi
}
M='lyxref: nicht unterstuetzt'
fall "import mit Alias" 120 "$M: import mit Alias" 'import tests.lyx.data.pointmod as pm; fn main(): int64 { return 0; }'
fall "methodenlose Klasse ohne Startwert ist ein Objekt (#3880)" 7 '' 'type K = class { a: int64; }; fn main(): int64 { var k: K; k.a := k.a + 7; return k.a; }'
fall "Klasse mit implements laeuft (#3886)" 4 '' 'type I = interface { fn F(): int64; }; type K = class implements I { fn F(): int64 { return 4; } }; fn main(): int64 { var i: I := new K(); return i.F(); }'
fall "f64 % f64" 120 "$M: Operator auf f64" 'fn main(): int64 { var x: f64 := 1.5; var y: f64 := x % 2.0; return 0; }'
fall "defer mit Block laeuft am Blockende (#3886)" 3 '' 'var g: int64; fn f() { var k: int64 := 1; defer { g := k; } k := 3; } fn main(): int64 { f(); return g; }'
fall "StrEquals, rotl/rotr, feste Konstanten (#3886)" 63 '' 'fn main(): int64 { var r: int64 := 0; if (StrEquals("ab"c, "ab"c) == 1) { r := r + 1; } if (StrEquals("ab"c, "ac"c) == 0) { r := r + 2; } if (StrEquals("ab"c, "abc"c) == 0) { r := r + 4; } if (rotl(1, 65) == 2) { r := r + 8; } if (rotl(-2, 4) == -17) { r := r + 16; } if (MAP_ANON == 34) { r := r + 32; } return r; }'
fall "catch mit anderem Typ" 120 "$M: catch" 'fn main(): int64 { try { throw 1; } catch (e: bool) { } return 0; }'
fall "throw bei angemeldetem defer" 120 "$M: throw" 'fn f() { PrintInt(1); } fn main(): int64 { defer f(); try { throw 1; } catch (e: int64) { } return 0; }'
fall "Wurf im Ausdruck: Rest laeuft nicht" 3 '' 'fn w(): int64 { throw 3; } fn main(): int64 { var z: int64 := 0; try { z := 8 / (w() - 3 + 0 * z); } catch (e: int64) { return e; } return 99; }'
fall "exit bei angemeldetem defer" 120 "$M: exit" 'fn main(): int64 { defer PrintInt(1); exit(3); return 0; }'
fall "Feld als Wert (Alias)" 120 "$M" 'fn main(): int64 { var a: int64[2]; var b: int64[2] := a; return 0; }'
fall "Index ausserhalb ohne Pruefung" 120 "$M: undefiniert" 'fn main(): int64 { var a: int64[2]; var i: int64 := 2; return a[i]; }'
fall "Index ausserhalb mit Pruefung" 1 'index out of bounds' 'fn main(): int64 { var a: int64[2]; var i: int64 := 2; return a[i]; }' --runtime-checks
fall "Endlosrekursion" 120 "$M: Rekursionstiefe" 'fn f(n: int64): int64 { return f(n + 1); } fn main(): int64 { return f(0); }'
# #3836: Feld, Element und Aufruf rechnen vorzeichenlos -- der Interpreter urteilt jetzt
# (vorher "Vorzeichen nicht festgelegt"). Gemessen wird der WERT ueber den Exitcode.
fall "uint64-Feld teilen rechnet vorzeichenlos" 7 '' 'type S = struct { d: uint64; }; fn main(): int64 { var s: S; s.d := 0 - 1; var q: int64 := s.d / 2; if (q == 9223372036854775807) { return 7; } return 0; }'
fall "uint64-Element vergleichen rechnet vorzeichenlos" 1 '' 'fn main(): int64 { var f: uint64[1]; f[0] := 0 - 1; if (f[0] > 1) { return 1; } return 0; }'
# Ein Rechenausdruck bleibt ohne Urteil: dort legt keine Quelle das Vorzeichen fest.
fall "uint64-Rechnung teilen ohne Regel" 120 "$M: Vorzeichen" 'fn main(): int64 { var u: uint64 := 0 - 1; var v: uint64 := 0; PrintInt((u + v) / 2); return 0; }'
fall "for ueber eine Map mit zwei Eintraegen: Reihenfolge nicht zugesichert" 120 "$M" 'fn main(): int64 { var m: Map<int64,int64> := {1: 2, 3: 4}; for k, v in m { PrintLn(k); } return 0; }'
fall "overflow_check(true): kein Ueberlauf, Urteil (#4031)" 6 '' 'fn main(): int64 { @overflow_check(true); var a: int64 := 3; return a * 2; }'
fall "overflow_check(true): Ueberlauf ohne Urteil" 120 "$M: Ueberlauf" 'fn main(): int64 { @overflow_check(true); var a: int64 := 9223372036854775807; var b: int64 := a + 1; return 0; }'
fall "open ausserhalb des Arbeitsverzeichnisses" 120 "$M: open ausserhalb" 'fn main(): int64 { return open("/etc/passwd"c, 0, 0); }'
fall "open mit .." 120 "$M: open ausserhalb" 'fn main(): int64 { return open("a/../../x"c, 0, 0); }'
fall "fremder Deskriptor" 120 "$M: Deskriptor" 'fn main(): int64 { return close(1); }'
PF='import std.rt.muster; var s: int64; fn main(): int64 { var a: int64[8]; parallel for i := 0 to 7 {'
fall "parallel for: Ausgabe im Rumpf" 120 "$M: parallel for" "$PF PrintInt(i); } return 0; }"
fall "parallel for: Nachbarelement gelesen" 120 "$M: parallel for" "$PF a[i] := a[0] + 1; } return 0; }"
fall "parallel for: atomar beschrieben und gelesen" 120 "$M: parallel for" "$PF atomic_fetch_add(@s, 1); a[i] := s; } return 0; }"
fall "parallel for: Modulvariable ohne atomic" 120 "$M: parallel for" "$PF s := s + i; } return 0; }"
fall "parallel for: Modulvariable hinter gleichnamigem Block-Local" 120 "$M: parallel for" "$PF { var s: int64 := 0; } s := s + i; } return 0; }"
fall "parallel for: Map statt Feld" 120 "$M: parallel for" 'import std.rt.muster; fn main(): int64 { var m: Map<int64,int64> := {}; parallel for i := 0 to 7 { m[i] := i; } return 0; }'
fall "Merkmalserkennung im Programm" 120 "$M: Merkmalserkennung" 'import std.cpu.features; fn main(): int64 { PrintInt(CpuHasSHANI()); return 0; }'
fall "cpu_id im Programm" 120 "$M: Builtin oder importierte Funktion \`cpu_id\`" 'fn main(): int64 { PrintInt(cpu_id(0, 0, 0)); return 0; }'
fall "Prozessstart ausser echo/true/false" 120 "$M: Prozessstart" 'import std.os; fn main(): int64 { return exec("/bin/cat"c, ""c, ""c, ""c, ""c); }'
fall "Aufruf in der Schleifengrenze" 120 "$M: Aufruf" 'fn g(): int64 { return 2; } fn main(): int64 { for i := 0 to g() { } return 0; }'
fall "Schleifengrenze aendert sich" 120 "$M: Schleifengrenze" 'fn main(): int64 { var n: int64 := 2; for i := 0 to n { n := 5; } return 0; }'
fall "Division durch null" 136 '' 'fn main(): int64 { var n: int64 := 0; return 7 / n; }'
fall "Frontend lehnt ab" 2 'lyxref: Frontend lehnt ab' 'fn main(): int64 { return gibtesnicht; }'

# x86- und arm64-Bau muessen auch auf Zufallsprogrammen bytegleich urteilen
# (Gegenmittel gegen einen Compilerfehler im Interpreter, #3466).
ab=0
for n in 1 2 3 4 5 6 7 8; do
  bash "$ROOT/tests/differenz_zufall_test.sh" --erzeuge $n > "$TMP/z.lyx"
  lauf x86 "$TMP/z.lyx"; a=$?; mv "$TMP/out" "$TMP/out.x86"
  lauf arm64 "$TMP/z.lyx"; b=$?
  [ $a = $b ] && cmp -s "$TMP/out" "$TMP/out.x86" || ab=$((ab+1))
done
if [ $ab = 0 ]; then ok "x86 und arm64 bytegleich auf 8 Zufallsprogrammen"; else no "x86 != arm64 auf $ab Programmen"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
