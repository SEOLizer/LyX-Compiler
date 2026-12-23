#!/usr/bin/env bash
# tests/zeiger_z6_2813_test.sh -- #2813/#2837, Nutzerentscheidung 2026-12-22:
#   `as?`/`is` auf ^T, `^int64[4]` (Zeiger auf Feld fester Laenge, `p^[i]`),
#   `self.f^`, Startwert einer Modulvariable, @redundant; abgelehnt: `p.feld`, `p + n`.
# Geprueft wird die WIRKUNG (gelesene/geschriebene Werte, Laufzeitabbruch) auf x86-64 und,
# falls qemu da ist, arm64 und riscv64; dazu je jede abgelehnte Form mit ihrer Meldung,
# und zu jeder Zulassung der Gegenfall (beide Seiten).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME QUELLE ERWARTUNG [Schalter]  -- je Ziel uebersetzen, ausfuehren, Ausgabe vergleichen
lauf() {
  local name=$1 src=$2 want=$3 fl=$4 t q got
  for t in linux linux-arm64 linux-riscv64; do
    q=""
    [ $t = linux-arm64 ] && q=${QEMU_ARM64:-qemu-fehlt}
    [ $t = linux-riscv64 ] && q=${QEMU_RISCV64:-qemu-fehlt}
    [ -n "$q" ] && ! command -v $q >/dev/null && { echo "SKIP $name-$t: $q fehlt"; continue; }
    if ! "$LYXC" --std-path="$ROOT" $fl --target=$t "$src" -o "$TMP/$name.$t" >"$TMP/$name.err" 2>&1; then no "$name-$t" "$(grep -h error "$TMP/$name.err" | head -1)"; continue; fi
    got="$($q "$TMP/$name.$t" 2>&1 | tr '\n' ' ')"
    [ "$got" = "$want" ] && ok "$name-$t" || no "$name-$t" "got='$got' want='$want'"
  done
}

# ---- as?/is auf ^T ----------------------------------------------------------------
cat > "$TMP/astyp.lyx" <<'LYX'
import src.std.io;
type Base = class { x: int64; fn Create() {} virtual fn Who(): int64 { return 1; } }
type Der = class extends Base { fn Create() {} override fn Who(): int64 { return 2; } }
type Other = class extends Base { fn Create() {} override fn Who(): int64 { return 3; } }
fn main(): int64 {
  var d: Der := new Der(); d.x := 7;
  var b: Base := d;
  var pb: ^Base := b as ^Base;
  var o: Other := new Other();
  var pn: ^Base := o as ^Base;
  var nul: ^Base := null;
  if (pb is Der) { PrintInt(1); } else { PrintInt(0); }
  if (pb is Other) { PrintInt(1); } else { PrintInt(0); }
  if (pb is ^Der) { PrintInt(1); } else { PrintInt(0); }
  if (nul is Base) { PrintInt(1); } else { PrintInt(0); }
  PrintLn("");
  var q: Der := pb as? Der;
  if (q != null) { PrintInt(q.x); } else { PrintInt(0 - 1); }
  var q2: Der := pn as? Der;
  if (q2 == null) { PrintInt(88); } else { PrintInt(0 - 2); }
  var q3: ^Der := pb as? ^Der;
  if (q3 != null) { PrintInt(q3^.x); } else { PrintInt(0 - 3); }
  var q4: ^Der := pn as? ^Der;
  if (q4 == null) { PrintInt(99); } else { PrintInt(0 - 4); }
  PrintLn("");
  var x: int64 := 5;
  var px: ^int64 := @x;
  var r: ^int64 := px as? ^int64;
  if (r != null) { PrintInt(r^); }
  var r2: ^void := px as? ^void;
  if (px is ^int64) { PrintInt(1); } else { PrintInt(0); }
  if (px is ^void) { PrintInt(1); } else { PrintInt(0); }
  var pz: ^int64 := null;
  if (pz is ^int64) { PrintInt(1); } else { PrintInt(0); }
  var pzn: ^int64 := pz as? ^int64;
  if (pzn == null) { PrintInt(7); }
  PrintLn("");
  return 0;
}
LYX
lauf astyp "$TMP/astyp.lyx" "1010 788799 51107 "

# ---- ^int64[4]: p^[i] ---------------------------------------------------------------
cat > "$TMP/feldzeiger.lyx" <<'LYX'
import src.std.io;
type H = struct { pz: ^int64[3]; n: int64; };
var gz: int64[3];
var gstart: ^int64[3] := @gz;
fn setze(p: ^int64[4], i: int64, v: int64) { p^[i] := v; }
fn lies(p: ^int64[4], i: int64): int64 { return p^[i]; }
fn gib(): ^int64[3] { return @gz; }
fn main(): int64 {
  var a: int64[4]; a[0] := 10; a[1] := 11; a[2] := 12; a[3] := 13;
  var p: ^int64[4] := @a;
  PrintInt(p^[0]); PrintInt(p^[3]); PrintLn("");
  p^[1] := 77; PrintInt(a[1]); PrintLn("");
  setze(p, 2, 55); PrintInt(lies(p, 2)); PrintInt(a[2]); PrintLn("");
  var i: int64 := 3;
  p^[i] := p^[i] + 1; PrintInt(a[3]); PrintLn("");
  var h: H; h.pz := @gz; h.pz^[1] := 5; PrintInt(gz[1]); PrintInt(h.pz^[1]); PrintLn("");
  gib()^[2] := 8; PrintInt(gz[2]); PrintLn("");
  gstart^[0] := 6; PrintInt(gz[0]); PrintLn("");
  var pp: ^^int64[4] := @p; pp^^[3] := 9; PrintInt(a[3]); PrintLn("");
  var s: pchar[2]; s[0] := "x"; s[1] := "hallo";
  var ps: ^pchar[2] := @s; PrintLn(ps^[1]); ps^[0] := "neu"; PrintLn(s[0]);
  var u: uint64[2]; var pu: ^uint64[2] := @u; pu^[1] := 0 - 1; PrintInt(u[1] == pu^[1]); PrintLn("");
  var o: ^int64[4] := null; if (o == null) { PrintInt(1); } PrintLn("");
  var v: ^void := p; var back: ^int64[4] := v; PrintInt(back^[0]); PrintLn("");
  return 0;
}
LYX
lauf feldzeiger "$TMP/feldzeiger.lyx" "1013 77 5555 14 55 8 6 9 hallo neu 1 1 10 "

# Grenzpruefung nach den bestehenden Regeln: lesen und schreiben, jeder Index 0..3 geht, 4 bricht ab
for op in lesen schreiben; do
  if [ $op = lesen ]; then body='PrintInt(p^[i]);'; else body='p^[i] := 5;'; fi
  cat > "$TMP/grenze.lyx" <<LYX
import src.std.io;
fn zugriff(p: ^int64[4], i: int64) { $body }
fn main(): int64 {
  var a: int64[4]; var b: int64[4]; b[0] := 42;
  var p: ^int64[4] := @a;
  zugriff(p, 3); PrintStr("ok ");
  zugriff(p, 4); PrintStr("nach");
  return 0;
}
LYX
  for t in linux linux-arm64 linux-riscv64; do
    q=""; [ $t = linux-arm64 ] && q=${QEMU_ARM64:-qemu-fehlt}; [ $t = linux-riscv64 ] && q=${QEMU_RISCV64:-qemu-fehlt}
    [ -n "$q" ] && ! command -v $q >/dev/null && { echo "SKIP grenze-$op-$t"; continue; }
    "$LYXC" --std-path="$ROOT" --runtime-checks --target=$t "$TMP/grenze.lyx" -o "$TMP/gr.$t" >"$TMP/gr.err" 2>&1 || { no "grenze-$op-$t" "uebersetzt nicht"; continue; }
    out="$($q "$TMP/gr.$t" 2>&1)"; rc=$?
    { [ $rc -ne 0 ] && grep -q "index out of bounds" <<<"$out" && ! grep -q "nach" <<<"$out"; } && ok "grenze-$op-$t" || no "grenze-$op-$t" "rc=$rc out=$out"
  done
done
# Gegenseite: OHNE Pruefung bricht Index 4 nicht ab (bestehende Regel: Grenzen nur auf Anforderung)
"$LYXC" --std-path="$ROOT" "$TMP/grenze.lyx" -o "$TMP/gr.frei" >/dev/null 2>&1 && { out="$("$TMP/gr.frei" 2>&1)"; grep -q "nach" <<<"$out" && ok grenze-ohne-schalter || no grenze-ohne-schalter "$out"; }
printf '@bounds_check(true)\nfn main(): int64 { var a: int64[4]; var p: ^int64[4] := @a; var i: int64 := 4; p^[i] := 1; return 0; }\n' > "$TMP/bc.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/bc.lyx" -o "$TMP/bc" >"$TMP/bc.err" 2>&1; then out="$("$TMP/bc" 2>&1)"; rc=$?; { [ $rc -ne 0 ] && grep -q "out of bounds" <<<"$out"; } && ok grenze-direktive || no grenze-direktive "rc=$rc $out"; else no grenze-direktive "uebersetzt nicht"; fi

# ---- self.f^ im Klassenrumpf, Startwert einer Modulvariable --------------------------
cat > "$TMP/selff.lyx" <<'LYX'
import src.std.io;
type K = class {
  fn Create() {}
  fn Lies(): int64 { return self.z^ + self.arr^[1]; }
  fn Schreibe(v: int64) { self.z^ := v; self.arr^[0] := v + 1; }
  z: ^int64;
  arr: ^int64[2];
}
var mx: int64 := 3;
var ma: int64[2];
var mp: ^int64 := @mx;
var mf: ^int64[2] := @ma;
var my: int64 := mp^;
var spaeter: ^int64 := @unten;
var unten: int64 := 6;
fn main(): int64 {
  var x: int64 := 5; var a: int64[2]; a[1] := 20;
  var k: K := new K(); k.z := @x; k.arr := @a;
  PrintInt(k.Lies()); k.Schreibe(8); PrintInt(x); PrintInt(a[0]); PrintLn("");
  mp^ := 4; mf^[1] := 9; PrintInt(mx); PrintInt(ma[1]); PrintInt(my); PrintInt(spaeter^); PrintLn("");
  return 0;
}
LYX
lauf selff "$TMP/selff.lyx" "2589 4936 "

# ---- .lyu: `^int64[4]` in Signaturen (Schreiber und Leser), Quelle entfernt, arm64 nimmt den IR aus der .lyu
mkdir "$TMP/lu"
cat > "$TMP/lu/zf.lyx" <<'LYX'
unit zf;
pub fn setzef(p: ^int64[4], i: int64, v: int64) { p^[i] := v; }
pub fn liesf(p: ^int64[4], i: int64): int64 { return p^[i]; }
LYX
( cd "$TMP/lu" && "$LYXC" zf.lyx --std-path="$ROOT" --compile-unit --target=linux-arm64 -o zf.lyu >lu.log 2>&1 ) && rm "$TMP/lu/zf.lyx" || no lyu-feld-bau "$(grep -h error "$TMP/lu/lu.log" | head -1)"
printf 'import src.std.io;\nimport zf;\nfn main(): int64 { var a: int64[4]; var p: ^int64[4] := @a; setzef(p, 2, 31); PrintInt(liesf(p, 2)); PrintInt(a[2]); return 0; }\n' > "$TMP/lu/ok.lyx"
printf 'import zf;\nfn main(): int64 { var x: int64 := 1; setzef(x, 0, 1); return 0; }\n' > "$TMP/lu/nein.lyx"
if "$LYXC" "$TMP/lu/ok.lyx" --std-path="$ROOT" -I "$TMP/lu" --target=linux-arm64 -o "$TMP/lu/ok" >"$TMP/lu/ok.err" 2>&1; then
  if command -v ${QEMU_ARM64:-qemu-fehlt} >/dev/null; then
    [ "$(${QEMU_ARM64} "$TMP/lu/ok")" = "3131" ] && ok lyu-feldzeiger-rundlauf || no lyu-feldzeiger-rundlauf "falscher Wert"
  else ok lyu-feldzeiger-uebersetzt; fi
else no lyu-feldzeiger-rundlauf "$(grep -h error "$TMP/lu/ok.err" | head -1)"; fi
if "$LYXC" "$TMP/lu/nein.lyx" --std-path="$ROOT" -I "$TMP/lu" --target=linux-arm64 -o "$TMP/lu/nein" >"$TMP/lu/nein.err" 2>&1; then no lyu-feldzeiger-int-abgelehnt "ohne Fehler"
else grep -q "falschem Typ" "$TMP/lu/nein.err" && ok lyu-feldzeiger-int-abgelehnt || no lyu-feldzeiger-int-abgelehnt "$(grep -h error "$TMP/lu/nein.err" | head -1)"; fi

# ---- Zielpruefung ueber die Unit-Grenze (Kennzahl des Ziels in der Signaturtabelle) -----------
mkdir "$TMP/ug"
cat > "$TMP/ug/zg.lyx" <<'LYX'
unit zg;
pub fn nimmI(p: ^int64): int64 { return p^; }
pub fn gibI(p: ^int64): ^int64 { return p; }
pub fn nimmV(p: ^void): int64 { return 0; }
pub fn nimmF(p: ^int64[4]): int64 { return p^[0]; }
pub fn nimmPP(p: ^^int64): int64 { return 0; }
LYX
ug() { # NAME RUMPF -> Meldung (leer = uebersetzt) -- Quelle der Unit per -I
  printf 'import zg;\nfn main(): int64 {\n var x: int64 := 1; var y: int32 := 1; var a: int64[4]; var b: int64[5]; var q: ^int64 := @x; var q32: ^int32 := (@x) as ^int32; var pa: ^int64[4] := @a; var vp: ^void := q;\n %s\n return 0; }\n' "$2" > "$TMP/ug/m.lyx"
  "$LYXC" "$TMP/ug/m.lyx" --std-path="$ROOT" -I "$TMP/ug" -o "$TMP/ug/m" >"$TMP/ug/m.err" 2>&1 && echo "" || grep -h 'error' "$TMP/ug/m.err" | head -1
}
ugja()   { r="$(ug "$1" "$2")"; [ -z "$r" ] && ok "$1" || no "$1" "abgewiesen: $r"; }
ugnein() { r="$(ug "$1" "$2")"; grep -q -- "$3" <<<"$r" && ok "$1" || no "$1" "keine Meldung '$3': '$r'"; }
ugja   unit-ziel-gleich       'var r: int64 := nimmI(@x) + nimmI(q) + nimmI(null) + nimmV(@x) + nimmV(q32) + nimmF(@a) + nimmF(pa) + nimmI(vp as ^int64); var g: ^int64 := gibI(q); var h: ^void := gibI(q); var pp: ^^int64 := @q; r := nimmPP(pp);'
ugnein unit-ziel-anderes      'var r: int64 := nimmI(q32);'                  'importierten Signatur'
ugnein unit-ziel-at-anderes   'var r: int64 := nimmI((@x) as ^int32);'       'importierten Signatur'
ugnein unit-ziel-at-schmal    'var r: int64 := nimmI(@y);'                   'schmalen Skalar'
ugnein unit-ziel-feldlaenge   'var r: int64 := nimmF(@b);'                   'importierten Signatur'
ugnein unit-ziel-feld-skalar  'var r: int64 := nimmF(q);'                    'importierten Signatur'
ugnein unit-ziel-skalar-feld  'var r: int64 := nimmI(pa);'                   'importierten Signatur'
ugnein unit-ziel-zeigerzeiger 'var r: int64 := nimmPP(q);'                   'importierten Signatur'
ugnein unit-rueckgabe-anderes 'var g: ^int32 := gibI(q);'                    'importierten Signatur\|Zeigertyp passt nicht'
ugja   unit-rueckgabe-gleich  'var g: ^int64 := gibI(q); var v: ^void := gibI(q);'
# dieselben Faelle ueber die .lyu (Quelle entfernt, arm64): die Kennzahl steht in der Signatur
( cd "$TMP/ug" && "$LYXC" zg.lyx --std-path="$ROOT" --compile-unit --target=linux-arm64 -o zg.lyu >ug.log 2>&1 ) && mv "$TMP/ug/zg.lyx" "$TMP/ug/zg.lyx.weg" || no unit-lyu-bau "$(grep -h error "$TMP/ug/ug.log" | head -1)"
printf 'import zg;\nfn main(): int64 { var x: int64 := 1; var q32: ^int32 := (@x) as ^int32; return nimmI(q32); }\n' > "$TMP/ug/l1.lyx"
printf 'import zg;\nimport src.std.io;\nfn main(): int64 { var x: int64 := 7; var q: ^int64 := @x; PrintInt(nimmI(q)); return 0; }\n' > "$TMP/ug/l2.lyx"
if "$LYXC" "$TMP/ug/l1.lyx" --std-path="$ROOT" -I "$TMP/ug" --target=linux-arm64 -o "$TMP/ug/l1" >"$TMP/ug/l1.err" 2>&1; then no unit-lyu-anderes-ziel "ohne Fehler"
else grep -q "importierten Signatur" "$TMP/ug/l1.err" && ok unit-lyu-anderes-ziel || no unit-lyu-anderes-ziel "$(grep -h error "$TMP/ug/l1.err" | head -1)"; fi
if "$LYXC" "$TMP/ug/l2.lyx" --std-path="$ROOT" -I "$TMP/ug" --target=linux-arm64 -o "$TMP/ug/l2" >"$TMP/ug/l2.err" 2>&1; then
  if command -v ${QEMU_ARM64:-qemu-fehlt} >/dev/null; then [ "$(${QEMU_ARM64} "$TMP/ug/l2")" = "7" ] && ok unit-lyu-gleiches-ziel || no unit-lyu-gleiches-ziel "falscher Wert"; else ok unit-lyu-gleiches-ziel-uebersetzt; fi
else no unit-lyu-gleiches-ziel "$(grep -h error "$TMP/ug/l2.err" | head -1)"; fi

# ---- @redundant: `@y` ist Warnung (--verify-tmr: Fehler), das Schreiben ueber den Zeiger geht verloren
cat > "$TMP/red.lyx" <<'LYX'
import src.std.io;
@redundant
var gx: int64 := 5;
fn main(): int64 {
  @redundant
  var y: int64 := 1;
  var p: ^int64 := @y; p^ := 3; PrintInt(y);
  var q: ^int64 := @gx; q^ := 9; PrintInt(gx); PrintLn("");
  return 0;
}
LYX
"$LYXC" --std-path="$ROOT" "$TMP/red.lyx" -o "$TMP/red" >"$TMP/red.err" 2>&1
[ "$(grep -c 'Adresse-von umgeht die TMR' "$TMP/red.err")" = 2 ] && ok redundant-warnung || no redundant-warnung "$(grep -h warning "$TMP/red.err" | head -2)"
[ "$("$TMP/red" 2>&1 | tr '\n' ' ')" = "15 " ] && ok redundant-schreiben-verloren || no redundant-schreiben-verloren "$("$TMP/red" 2>&1)"
if "$LYXC" --std-path="$ROOT" --verify-tmr "$TMP/red.lyx" -o "$TMP/red2" >"$TMP/red2.err" 2>&1; then no redundant-verify-fehler "ohne Fehler"; else grep -q 'error: @y: Adresse-von umgeht' "$TMP/red2.err" && ok redundant-verify-fehler || no redundant-verify-fehler "$(grep -h error "$TMP/red2.err" | head -1)"; fi
# Gegenseite: ein Zeiger auf eine gewoehnliche Variable schreibt durch
printf 'import src.std.io;\nfn main(): int64 { var y: int64 := 1; var p: ^int64 := @y; p^ := 3; PrintInt(y); return 0; }\n' > "$TMP/red3.lyx"
"$LYXC" --std-path="$ROOT" "$TMP/red3.lyx" -o "$TMP/red3" >"$TMP/red3.err" 2>&1 && [ "$("$TMP/red3")" = "3" ] && ! grep -q TMR "$TMP/red3.err" && ok redundant-gegenfall || no redundant-gegenfall "$(cat "$TMP/red3.err" | head -2)"

# ---- abgelehnt und zugelassen: nein NAME RUMPF MELDUNG / ja NAME RUMPF -----------------
# Rahmen: Struct S, Klassen B/D, Zeiger und Felder zum Probieren.
rahmen() {
  printf 'import src.std.io;\ntype S = struct { a: int64; r: int64[4]; };\ntype B = class { x: int64; fn Create() {} virtual fn W(): int64 { return 1; } }\ntype D = class extends B { fn Create() {} override fn W(): int64 { return 2; } }\ncon N := 4;\nvar ga: int64[4];\nfn main(): int64 {\n var x: int64 := 1; var a: int64[4]; var b: int64[5]; var d: int64[]; var fl: f64[4]; var s: S; var o: B := new D();\n var p: ^int64 := @x; var pa: ^int64[4] := @a; var ps: ^S := @s; var pb: ^B := o as ^B; var vp: ^void := p;\n %s\n return 0; }\n' "$1" > "$TMP/n.lyx"
}
nein() {
  rahmen "$2"
  if "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n.bin" >"$TMP/n.err" 2>&1; then no "$1" "ohne Fehler"; return; fi
  grep -q -- "$3" "$TMP/n.err" && ok "$1" || no "$1" "keine Meldung '$3': $(grep -h error "$TMP/n.err" | head -2)"
}
ja() {
  rahmen "$2"
  if "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n.bin" >"$TMP/n.err" 2>&1; then ok "$1"; else no "$1" "abgewiesen: $(grep -h error "$TMP/n.err" | head -2)"; fi
}
# Nutzerentscheidung: kein p.feld, keine Zeigerarithmetik -- aber p^.feld und der Cast-Weg gehen
nein abgelehnt-p-feld        'ps.a := 1;'                                   'keine Felder'
nein abgelehnt-p-feld-lesen  'var z: int64 := ps.a;'                        'keine Felder'
nein abgelehnt-p-plus        'var q: ^int64 := p + 1;'                      'nur == und'
nein abgelehnt-p-minus       'var q: ^int64 := p - 1;'                      'nur == und'
nein abgelehnt-p-plus-ganzzahl 'var q: int64 := 2 + p;'                     'nur == und'
nein abgelehnt-zeigerdifferenz 'var q: int64 := p - p;'                     'nur == und'
nein abgelehnt-p-index       'var z: int64 := p[0];'                        'keine Felder'
nein abgelehnt-feldzeiger-plus 'var q: ^int64[4] := pa + 1;'                'nur == und'
nein abgelehnt-feldzeiger-feld 'var z: int64 := pa.r;'                      'keine Felder'
ja   zugelassen-p-hat-feld   'ps^.a := 4; var z: int64 := ps^.a; if (p == p) {} if (p != null) {}'
ja   zugelassen-adressrechnung 'var q: ^int64 := ((p as int64) + 8) as ^int64; var u: ^int64 := p;'
# ^T[N]
nein feld-andere-laenge      'var q: ^int64[4] := @b;'                      'Zeigertyp passt nicht'
nein feld-dynamisch          'var q: ^int64[4] := @d;'                      'Zeigertyp passt nicht'
nein feld-in-skalarzeiger    'var q: ^int64 := pa;'                         'Zeigertyp passt nicht'
nein skalarzeiger-in-feld    'var q: ^int64[4] := p;'                       'Zeigertyp passt nicht'
nein feld-ganzes-lesen       'var y: int64[4] := pa^;'                      'nur Indexzugriff'
nein feld-ganzes-schreiben   'pa^ := a;'                                    'nur Indexzugriff'
ja   feld-f64                    'var q: ^f64[4] := @fl; q^[1] := 2.5; var y: f64 := q^[1];'
ja   feld-schmal                 'var a8: int8[4]; var q: ^int8[4] := @a8; q^[1] := 5; var y: int64 := q^[1];'
nein feld-groesse-null       'var q: ^int64[0] := null;'                    'positive Ganzzahlkonstante'
nein feld-struct-feld        'var q: ^int64[4] := @s.r;'                    'Struct-Feld'
nein feld-int-in-zeiger      'var q: ^int64[4] := x;'                       'Zeiger erwartet'
ja   feld-zulaessig          'var q: ^int64[4] := @a; var r: ^int64[N] := @ga; q^[2] := 1; var y: int64 := r^[3]; var v: ^void := q; if (q == null) {}'
# as?/is
nein astyp-void-quelle       'var z: ^int64 := vp as? ^int64;'              'ungetypter Zeiger'
nein astyp-void-is           'if (vp is ^int64) {}'                         'ungetypter Zeiger'
nein astyp-anderes-ziel      'var z: ^int32 := p as? ^int32;'               'immer .nein'
nein astyp-anderes-ziel-is   'if (p is ^int32) {}'                          'immer .nein'
nein astyp-skalar-klassenziel 'var z: B := p as? B;'                        'ohne Klassenziel'
nein astyp-struct-quelle     'if (ps is S) {}'                              'KLASSE'
nein astyp-struct-quelle-as  'var z: D := ps as? D;'                        'KLASSE'
nein astyp-feldzeiger-klasse 'var z: B := pa as? B;'                        'ohne Klassenziel'
nein astyp-klasse-skalarziel 'var z: int64 := pb as? int64;'                'Klasse'
nein astyp-nichtzeiger-ziel  'var z: ^int64 := x as? ^int64;'               'braucht einen Zeiger'
ja   astyp-zulaessig         'var z: ^int64 := p as? ^int64; var q: ^void := p as? ^void; var d2: D := pb as? D; var e: ^D := pb as? ^D; if (pb is D) {} if (pb is ^D) {} if (p is ^int64) {} if (pa is ^int64[4]) {}'

echo "zeiger_z6_2813: $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
