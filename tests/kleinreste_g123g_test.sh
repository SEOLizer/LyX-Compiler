#!/usr/bin/env bash
# tests/kleinreste_g123g_test.sh -- Kleinreste Tanz 1+2+3, Strang G
# (#3233 #3234; weitere Abschnitte siehe unten).
#
# Gemessen wird die WIRKUNG am Erzeugnis (Ausgabe des laufenden Programms),
# nicht die Uebersetzbarkeit. Je Fall beide Seiten: das Gekuerzte/Bool-Gedruckte
# stimmt UND der unbeteiligte Nachbar (int64-Element, int64-Aufruf) bleibt wie er ist.
#
#   #3233  Print eines bool-Aufrufs ueber Funktionszeiger druckt true/false, nicht 1/0
#   #3234  [N]u8/u16/i8/i32-Elemente werden beim Speichern gekuerzt (x86, arm64, riscv64)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

quelle() { cat > "$TMP/$1.lyx"; }
uebers() {
  ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target="${2:-linux}" "$TMP/$1.lyx" -o "$TMP/$1.bin" ) >"$TMP/$1.log" 2>&1
  RC=$?
}
# fall <name> <ziel: linux|arm64|riscv> <erwartete Ausgabe> <Beschreibung>
fall() {
  local n="$1" t="$2" erw="$3" was="$4" ausf=""
  case "$t" in
    arm64)  [ -n "$QEMU_ARM64" ]   || { bad "$was (arm64-Emulator fehlt -- NICHT gemessen)"; return; }; ausf="$QEMU_ARM64";;
    riscv)  [ -n "$QEMU_RISCV64" ] || { bad "$was (riscv64-Emulator fehlt -- NICHT gemessen)"; return; }; ausf="$QEMU_RISCV64";;
  esac
  uebers "$n" "$t"
  if [ "$RC" != "0" ]; then bad "$was (uebersetzt nicht: $(grep -m1 -iE 'error|kann' "$TMP/$n.log" | cut -c1-120))"; return; fi
  local got; got=$( ( ulimit -v 4000000; $ausf "$TMP/$n.bin" ) 2>&1 | grep -v '^$' )
  if [ "$got" = "$erw" ]; then ok "$was"; else bad "$was (erwartet '$(echo "$erw" | tr '\n' '|')', bekommen '$(echo "$got" | head -8 | tr '\n' '|')')"; fi
}

# --- #3233 --------------------------------------------------------------------
quelle fp_bool <<'E'
fn rb(): bool { return true; }
fn rf(): bool { return false; }
fn ri(): int64 { return 1; }
type Cb = fn(): bool;
var g: fn(): bool;
fn ueberParam(h: fn(): bool): void { PrintLn(h()); }
fn main(): int64 {
  var f: fn(): bool := rb;
  PrintLn(f());
  var n: fn(): bool := rf;
  PrintLn(n());
  var t: [2]fn(): bool;
  t[0] := rb;
  t[1] := rf;
  PrintLn(t[0]());
  PrintLn(t[1]());
  g := rb;
  PrintLn(g());
  ueberParam(rf);
  var c: Cb := rb;
  PrintLn(c());
  var l := fn(): bool { return true; };
  PrintLn(l());
  var gi: fn(): int64 := ri;
  PrintLn(gi());
  return 0;
}
E
fall fp_bool linux "true
false
true
false
true
false
true
true
1" "#3233 x86: bool-Aufruf ueber Zeiger (Local, Feld, Global, Parameter, Alias, Lambda) druckt true/false, int64-Zeiger weiter 1"

# --- #3234 --------------------------------------------------------------------
quelle schmal <<'E'
var ga: [2]u8;
fn main(): int64 {
  var b: [2]u8;
  b[0] := 300;
  PrintLn(b[0] as int64);
  var c: [2]u16;
  c[1] := 70000;
  PrintLn(c[1] as int64);
  var d: [2]int32;
  d[0] := 5000000000;
  PrintLn(d[0] as int64);
  var s: [3]i8;
  s[0] := 200;
  var k: int64 := 1;
  s[k] := 129;
  PrintLn(s[0] as int64);
  PrintLn(s[1] as int64);
  var e: u8[] := new u8[3];
  e[0] := 300;
  PrintLn(e[0] as int64);
  ga[1] := 300;
  PrintLn(ga[1] as int64);
  var w: [2]int64;
  w[0] := 5000000000;
  PrintLn(w[0]);
  var m: [2]u8;
  m[0] := 255;
  PrintLn(m[0] as int64);
  return 0;
}
E
ERW="44
4464
705032704
-56
-127
44
44
5000000000
255"
for t in linux arm64 riscv; do
  fall schmal "$t" "$ERW" "#3234 $t: schmale Array-Elemente werden beim Speichern gekuerzt, int64-Element und Grenzwert 255 bleiben"
done

# --- #3359 --------------------------------------------------------------------
# rc und Meldung: das Erzeugnis bricht mit rc 1 und "integer overflow detected" ab.
bricht() {
  local n="$1" t="$2" was="$3" ausf=""
  case "$t" in
    arm64) ausf="$QEMU_ARM64";; riscv) ausf="$QEMU_RISCV64";;
  esac
  uebers "$n" "$t"
  if [ "$RC" != "0" ]; then bad "$was (uebersetzt nicht: $(grep -m1 -iE 'error|kann' "$TMP/$n.log" | cut -c1-120))"; return; fi
  local got rc; got=$( ( ulimit -v 4000000; $ausf "$TMP/$n.bin" ) 2>&1 ); rc=$?
  if [ "$rc" = "1" ] && echo "$got" | grep -q "integer overflow detected"; then ok "$was"
  else bad "$was (rc=$rc, Ausgabe '$(echo "$got" | head -2 | tr '\n' '|')')"; fi
}
quelle ovf_i32 <<'E'
@overflow_check(true);
fn main(): int64 {
  var a: int32 := 2147483646;
  var b: int32 := a + 1;
  PrintLn(b as int64);
  var c: int32 := b + 1;
  PrintLn(c as int64);
  return 0;
}
E
quelle ovf_u8 <<'E'
@overflow_check(true);
fn main(): int64 {
  var a: u8 := 245;
  var b: u8 := a + 10;
  PrintLn(b as int64);
  var c: u8 := b + 1;
  PrintLn(c as int64);
  return 0;
}
E
quelle ovf_elem <<'E'
@overflow_check(true);
fn main(): int64 {
  var v: [2]u8;
  var a: u8 := 250;
  v[0] := a + 5;
  PrintLn(v[0] as int64);
  v[1] := a + 6;
  PrintLn(v[1] as int64);
  return 0;
}
E
for t in linux arm64 riscv; do
  bricht ovf_i32 "$t" "#3359 $t: int32 2147483647 + 1 bricht ab"
  bricht ovf_u8 "$t" "#3359 $t: u8 255 + 1 bricht ab"
  bricht ovf_elem "$t" "#3359 $t: u8-Arrayelement 250 + 6 bricht ab"
done
# der Grenzwert selbst (erste Ausgabe) kam noch heraus: nicht schon der erste Wert bricht
for t in linux arm64 riscv; do
  ausf=""; case "$t" in arm64) ausf="$QEMU_ARM64";; riscv) ausf="$QEMU_RISCV64";; esac
  uebers ovf_i32 "$t"
  g=$( ( ulimit -v 4000000; $ausf "$TMP/ovf_i32.bin" ) 2>/dev/null | head -1 )
  if [ "$g" = "2147483647" ]; then ok "#3359 $t: der Grenzwert int32 2147483647 selbst bricht nicht ab"; else bad "#3359 $t: Grenzwert gibt '$g'"; fi
done

# Bereich der Direktive: positionsabhaengig -- `b` steht VOR ihr und rechnet modulo.
quelle ovf_pos <<'E'
fn b(n: int64): int64 {
  var x: int64 := 9223372036854775807;
  var i: int64 := 0;
  while (i < 2) { i := i + 1; }
  if (n > 100) { return 0; }
  return x + n;
}
@overflow_check(true);
fn c(n: int64): int64 { return n + 1; }
fn main(): int64 {
  PrintLn(b(1));
  PrintLn(c(5));
  PrintLn(c(9223372036854775807));
  return 0;
}
E
for t in linux arm64 riscv; do
  ausf=""; case "$t" in arm64) ausf="$QEMU_ARM64";; riscv) ausf="$QEMU_RISCV64";; esac
  uebers ovf_pos "$t"
  g=$( ( ulimit -v 4000000; $ausf "$TMP/ovf_pos.bin" ) 2>&1 ); rc=$?
  erw="-9223372036854775808
6
lyxc: integer overflow detected"
  if [ "$RC" = "0" ] && [ "$g" = "$erw" ] && [ "$rc" = "1" ]; then ok "#3359 $t: Funktion VOR der Direktive wrappt, danach bricht ab"
  else bad "#3359 $t: Bereich (rc=$rc, '$(echo "$g" | tr '\n' '|')')"; fi
done
# kleine Funktion davor wird eingebettet (x86): sie darf den Schalter des Aufrufers nicht erben
quelle ovf_inl <<'E'
fn b(): int64 { var x: int64 := 9223372036854775807; var y: int64 := 1; return x + y; }
@overflow_check(true);
fn main(): int64 {
  PrintLn(b());
  return 0;
}
E
fall ovf_inl linux "-9223372036854775808" "#3359 x86: eingebettete Funktion vor der Direktive rechnet mit eigenem Stand"

# Schalter schlaegt nicht in importierte std-Units durch (HashFNV1a64 rechnet modulo 2^64)
quelle ovf_hash <<'E'
import std.hash;
@overflow_check(true);
fn main(): int64 {
  PrintLn(HashFNV1a64("abc"c));
  return 0;
}
E
for t in linux arm64 riscv; do
  fall ovf_hash "$t" "-1792535898324117685" "#3359 $t: HashFNV1a64 bricht mit eingeschaltetem Schalter nicht ab"
done

# Weitere arm64-Ziele: am Erzeugnis -- die Meldung steht NUR mit Schalter in der Binary
quelle ovf_an <<'E'
@overflow_check(true);
fn main(): int64 { var a: int64 := 9223372036854775807; var b: int64 := a + 1; PrintLn(b); return 0; }
E
quelle ovf_aus <<'E'
fn main(): int64 { var a: int64 := 9223372036854775807; var b: int64 := a + 1; PrintLn(b); return 0; }
E
for t in macos-arm64 windows-arm64 android-arm64; do
  uebers ovf_an "$t"; r1=$RC; cp "$TMP/ovf_an.bin" "$TMP/ovf_an_$t.bin"; cp "$TMP/ovf_an.log" "$TMP/ovf_an_$t.log"
  uebers ovf_aus "$t"; r2=$RC
  if [ "$r1" = "0" ] && [ "$r2" = "0" ] \
     && strings -a "$TMP/ovf_an_$t.bin" 2>/dev/null | grep -q "integer overflow detected" \
     && ! strings -a "$TMP/ovf_aus.bin" 2>/dev/null | grep -q "integer overflow detected" \
     && ! grep -q "nicht umgesetzt" "$TMP/ovf_an_$t.log"; then ok "#3359 $t: Pruefung im Erzeugnis nur mit Schalter, keine Warnung"
  else bad "#3359 $t: Erzeugnis (rc $r1/$r2)"; fi
done
if [ -n "$QEMU_ARM64" ]; then
  g=$( ( ulimit -v 4000000; "$QEMU_ARM64" "$TMP/ovf_an_android-arm64.bin" ) 2>&1 ); rc=$?
  if [ "$rc" = "1" ] && echo "$g" | grep -q "integer overflow detected"; then ok "#3359 android-arm64 (qemu): bricht ab"; else bad "#3359 android-arm64 laeuft nicht ab (rc=$rc)"; fi
fi
# Gegenseite: ein Ziel ohne Umsetzung warnt weiter (wasm32 setzt es seit #3389 um)
uebers ovf_an i386
if grep -q "nicht umgesetzt" "$TMP/ovf_an.log"; then ok "#3359 i386 warnt weiter, dass nicht geprueft wird"; else bad "#3359 i386: Warnung fehlt"; fi

# --- #3360 --------------------------------------------------------------------
# Inspect(struct/klasse): Feldinhalt statt <Adresse N>. Die Adresse eines
# verschachtelten Aggregats ist zur Laufzeit verschieden -- gemessen wird ihre FORM.
quelle insp_st <<'E'
type P = struct { a: int64; b: int64; };
type Q = struct { ok: bool; x: f64; s: pchar; p: P; };
type B = class { v: int64; };
type D = class extends B { w: int64; flag: bool; };
fn main(): int64 {
  var p: P;
  p.a := 1;
  Inspect(p);
  var q: Q;
  q.ok := true; q.x := 0.5; q.s := "hi";
  Inspect(q);
  var d: D := new D();
  d.v := 7; d.w := 8; d.flag := true;
  Inspect(d);
  var arr: [2]int64;
  Inspect(arr);
  return 0;
}
E
insp_st_pruefen() {
  local was="$1" got erw
  got=$(echo "$2" | sed -E 's/<Adresse [0-9]+>/<Adresse N>/g')
  erw=$'[Inspect:p] {a=1, b=0}\n[Inspect:q] {ok=true, x=0.500000, s=hi, p={a=0, b=0}}\n[Inspect:d] {v=7, w=8, flag=true}\n[Inspect:arr] [0, 0]'
  if [ "$got" = "$erw" ]; then ok "$was"; else bad "$was -- bekommen: $(echo "$got" | tr '\n' '|' | cut -c1-260)"; fi
}
uebers insp_st linux
if [ "$RC" = "0" ]; then insp_st_pruefen "#3360 x86-64: Inspect(struct/klasse) druckt {feld=wert}, struct-Feld und festes Array den Inhalt (#3389)" "$( ( ulimit -v 2000000; "$TMP/insp_st.bin" ) 2>&1 )"
else bad "#3360 x86-64 uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/insp_st.log" | cut -c1-100)"; fi
for t in arm64 riscv; do
  case "$t" in arm64) q="$QEMU_ARM64";; riscv) q="$QEMU_RISCV64";; esac
  [ -n "$q" ] || { bad "#3360 qemu fuer $t fehlt -- NICHT gemessen"; continue; }
  uebers insp_st "$t"
  if [ "$RC" = "0" ]; then insp_st_pruefen "#3360 $t (qemu): dieselbe Ausgabe wie x86-64" "$( ( ulimit -v 2000000; "$q" "$TMP/insp_st.bin" ) 2>&1 )"
  else bad "#3360 $t uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/insp_st.log" | cut -c1-100)"; fi
done
# CGN_INSPECT: tote Konstante, nirgends gelesen
if grep -q "CGN_INSPECT" "$ROOT/src/codegen_x86.lyx"; then bad "#3360 CGN_INSPECT steht noch in codegen_x86.lyx"; else ok "#3360 tote Konstante CGN_INSPECT ist entfernt"; fi
# f64 auf wasm32/esp32: Backend-Luecke, bleibt LAUT (keine falsche Ausgabe)
quelle insp_f <<'E'
fn main(): int64 { var h: f64 := 0.5; Inspect(h); return 0; }
E
for t in wasm32 esp32; do
  uebers insp_f "$t"
  if [ "$RC" != "0" ] && grep -qE "Inspect\(f64/f32\) gibt es auf diesem Ziel nicht|Builtin 403|passt nicht in 32 Bit" "$TMP/insp_f.log"; then ok "#3360 $t: Inspect(f64) scheitert weiter laut (Backend-Luecke, kein stiller Wert)"
  else bad "#3360 $t: Inspect(f64) rc=$RC -- Luecke geschlossen? Test und Issue nachziehen"; fi
done

# --- #3361 --------------------------------------------------------------------
# (a) .len/.length auf Arrays auf dem IR-Weg (vorher: "Typ nicht bestimmbar" / #2134)
quelle len_feld <<'E'
fn main(): int64 {
  var a: int64[] := new int64[4];
  var b: [3]int64;
  var c: array<int64>;
  var z: int64[];
  Print(a.len); PrintLn("");
  Print(a.length); PrintLn("");
  var n: int64 := b.len;
  PrintLn(n);
  PrintLn(b.length);
  PrintLn(z.len);
  push(c, 5); push(c, 6);
  PrintLn(c.len);
  PrintLn(a.len + b.len);
  return 0;
}
E
for t in linux arm64 riscv; do
  fall len_feld "$t" $'4\n4\n3\n3\n0\n2\n7' "#3361a .len/.length auf T[], [N]T, array<T> ($t)"
done

# (b) var a, b := obj.Methode() mit nicht-tupelwertiger Methode: Sema meldet
quelle zer_ok <<'E'
type T = class { x: int64; fn Mk(): int64 { return 3; } fn Zwei(): (int64, int64) { return (4, 5); } };
type U = class extends T { fn Drei(): int64 { var p, q := self.Zwei(); return p + q; } };
fn nimm(o: T): int64 { var a, b := o.Zwei(); return a + b; }
fn main(): int64 {
  var o: U := new U();
  var a, b := o.Zwei();
  PrintLn(a); PrintLn(b);
  PrintLn(o.Drei());
  PrintLn(nimm(o));
  return 0;
}
E
fall zer_ok linux $'4\n5\n9\n9' "#3361b tupelwertige Methode wird weiter zerlegt (Gegenprobe)"
quelle zer_bad1 <<'E'
type T = class { x: int64; fn Mk(): int64 { return 3; } };
fn main(): int64 { var o: T := new T(); var a, b := o.Mk(); PrintLn(a); return 0; }
E
quelle zer_bad2 <<'E'
type T = class { x: int64; fn Mk(): int64 { return 3; } fn Z(): int64 { var a, b := self.Mk(); return a; } };
fn main(): int64 { var o: T := new T(); PrintLn(o.Z()); return 0; }
E
for n in zer_bad1 zer_bad2; do
  uebers "$n" linux
  if [ "$RC" != "0" ] && grep -q "#2941" "$TMP/$n.log"; then ok "#3361b $n: nicht-tupelwertige Methode wird bei der Zerlegung gemeldet"
  else bad "#3361b $n: rc=$RC, keine Meldung #2941"; fi
done

# (c) cap() auf Nicht-Array auf x86 laut; Modulvariable und Feld bleiben gueltig
quelle cap_bad <<'E'
fn main(): int64 { var n: int64 := 3; PrintLn(cap(n)); return 0; }
E
uebers cap_bad linux
if [ "$RC" != "0" ] || ( ulimit -v 2000000; "$TMP/cap_bad.bin" ) 2>&1 | grep -q "#3361"; then
  # x86 meldet zur Uebersetzungszeit mit exit 1 (bin entsteht dann nicht)
  if grep -q "#3361" "$TMP/cap_bad.log"; then ok "#3361c cap(int64) auf x86 meldet statt still 0"; else bad "#3361c cap(int64): keine Meldung"; fi
else bad "#3361c cap(int64) uebersetzt still"; fi
quelle cap_ok <<'E'
var g: array<int64>;
type S = class { it: int64[]; fn Init() { self.it := new int64[8]; } };
fn main(): int64 {
  var a: array<int64>;
  push(a, 1); push(g, 1);
  var s: S := new S();
  PrintLn(cap(a)); PrintLn(cap(g)); PrintLn(cap(s.it));
  s.Init();
  PrintLn(cap(s.it));
  return 0;
}
E
fall cap_ok linux $'1024\n1024\n0\n8' "#3361c cap() auf lokales/globales dyn. Array und Feld liefert die Kapazitaet"

# (d) tote Stubs
if grep -qE "lowerDynArrayLen|lowerDynArrayFree" "$ROOT/src/ir_lower.lyx"; then bad "#3361d tote Stubs lowerDynArrayLen/Free stehen noch in ir_lower.lyx"; else ok "#3361d tote Stubs lowerDynArrayLen/Free sind entfernt"; fi

# (e) sizeof im Print auf dem IR-Weg
quelle sz <<'E'
type S = struct { a: int64; b: int64; }
fn main(): int64 { PrintLn(sizeof(S)); return 0; }
E
for t in linux arm64 riscv; do fall sz "$t" "16" "#3361e PrintLn(sizeof(S)) ($t)"; done

echo
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
